#!/bin/sh
# Tesflix requests, router side. Installed as /www/tesla-cgi/cgi-bin/tesla-req (CGI behind nginx
# /api/req) and linked to /usr/bin/tesla-req for cron.
#   CGI  GET  ?a=catalog | ?a=status
#        POST ?a=submit (JSON {prio,label,srcs,cell}) | ?a=cancel&id= | ?a=prio&id=&p= | ?a=cell&id= | ?a=sync
#   cron tesla-req sync   send waiting requests, refresh status, copy finished files to the SSD
# Talks to the tower over SSH with a key that can only run the request API (req.sh api).
# Requests made while the tower is unreachable wait in /root/tesla-req/outbox.
# Finished files are only downloaded over Wi-Fi, never over the phone hotspot, unless the
# request was marked "use phone data".

[ -f /etc/tesla/tesflix.conf ] && . /etc/tesla/tesflix.conf   # TOWER_TS_IP, PHONE_HOTSPOT_MATCH
HOST=${TOWER_TS_IP:-}; PORT=${TOWER_SSH_PORT:-22}
KEY=/etc/tesla/tower_key
S=/root/tesla-req; T=/tmp/tesla-req
mkdir -p "$S/outbox" "$S/cell" "$T"

# Which address to use for the tower. At home, talk to it directly on its LAN address: no Tailscale needed and
# no WireGuard encryption on the router's CPU for big deliveries. "Home" must be proven, because 192.168.1.x is
# on half the hotel networks in the world. All of these must match:
#   1. the uplink Wi-Fi name is HOME_WIFI_SSID
#   2. the gateway on that link answers from HOME_GATEWAY_MAC
#   3. TOWER_LAN_IP answers from TOWER_LAN_MAC on that same link (not via a router in between)
#   4. the tower answers SSH with the host key pinned for it (cryptographic; the other three can be faked)
# Only then is a route rule added that sends TOWER_LAN_IP straight out of the Wi-Fi (Tailscale's table would
# otherwise carry it); the rule is removed as soon as any check fails. Re-checked per uplink, cached 10 min.
RULE_PRIO=5200; RT=100   # route table 100 holds one route: the tower, out of the verified Wi-Fi device
home_rule() {   # home_rule add|del
	local lan=${TOWER_LAN_IP:-} dev
	[ -n "$lan" ] || return 0
	ip rule del to "$lan/32" lookup $RT priority $RULE_PRIO 2>/dev/null
	ip rule del to "$lan/32" lookup main priority $RULE_PRIO 2>/dev/null   # rule from an older version
	ip route flush table $RT 2>/dev/null
	[ "$1" = add ] || return 0
	# pinned to the Wi-Fi device: an Ethernet uplink (a Starlink router) may use the same 192.168.1.0/24
	dev=$(ifstatus trm_wwan 2>/dev/null | jsonfilter -q -e '@.l3_device')
	ip route add "$lan" dev "$dev" table $RT && ip rule add to "$lan/32" lookup $RT priority $RULE_PRIO
}
mac_of() {   # mac_of IP DEV: ask on DEV itself, never through a gateway
	ping -c1 -W1 -I "$2" "$1" >/dev/null 2>&1
	ip neigh show "$1" dev "$2" 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "lladdr") { print tolower($(i + 1)); exit }}'
}
lc() { echo "$1" | tr 'A-F' 'a-f'; }
at_home() {   # prints why not, returns 0 when home
	local ssid dev gw
	[ -n "${TOWER_LAN_IP:-}" ] && [ -n "${HOME_WIFI_SSID:-}" ] && [ -n "${HOME_GATEWAY_MAC:-}" ] && [ -n "${TOWER_LAN_MAC:-}" ] \
		|| { echo "home check not configured"; return 1; }
	ssid=$(jsonfilter -q -i /var/run/travelmate/travelmate.runtime.json -e '@.data.station_id' | cut -d/ -f2)
	echo "$ssid" | grep -qxE "$HOME_WIFI_SSID" || { echo "Wi-Fi '$ssid' is not home"; return 1; }
	dev=$(ifstatus trm_wwan 2>/dev/null | jsonfilter -q -e '@.l3_device')
	gw=$(ifstatus trm_wwan 2>/dev/null | jsonfilter -q -e '@.route[0].nexthop')
	[ -n "$dev" ] && [ -n "$gw" ] || { echo "uplink not up"; return 1; }
	[ "$(mac_of "$gw" "$dev")" = "$(lc "$HOME_GATEWAY_MAC")" ] || { echo "gateway MAC differs"; return 1; }
	[ "$(mac_of "$TOWER_LAN_IP" "$dev")" = "$(lc "$TOWER_LAN_MAC")" ] || { echo "tower MAC differs"; return 1; }
	return 0
}
pick_host() {
	local c="$T/tower_host" key why was
	PICKED=1; HOST=${TOWER_TS_IP:-}
	key="$(jsonfilter -q -i /var/run/travelmate/travelmate.runtime.json -e '@.data.station_id') $(ifstatus trm_wwan 2>/dev/null | jsonfilter -q -e '@["ipv4-address"][0].address')"
	if [ -n "$(find "$c" -mmin -10 2>/dev/null)" ] && [ "$(head -1 "$c")" = "$key" ]; then
		[ "$(sed -n 2p "$c")" = lan ] && HOST=$TOWER_LAN_IP; return 0
	fi
	was=$(sed -n 2p "$c" 2>/dev/null)
	if why=$(at_home); then
		home_rule add; HOST=$TOWER_LAN_IP
		if TMO=8 tower status >/dev/null 2>&1; then printf '%s\nlan\n' "$key" > "$c"
		else home_rule del; HOST=${TOWER_TS_IP:-}; why="tower host key or SSH failed"; printf '%s\nts\n%s\n' "$key" "$why" > "$c"; fi
	else
		home_rule del; printf '%s\nts\n%s\n' "$key" "$why" > "$c"
	fi
	[ "$(sed -n 2p "$c")" = "$was" ] || logger -t tesla "tower via $( [ "$(sed -n 2p "$c")" = lan ] && echo "home LAN (Wi-Fi name, gateway MAC, tower MAC and host key match)" || echo "Tailscale: $(sed -n 3p "$c")")"
}

# run the tower API: tower <command...>  (stdin passes through); gives up after $TMO seconds
tower() {
	[ -n "${PICKED:-}" ] || pick_host
	local tmo=${TMO:-20} p w rc
	exec 3<&0   # a background job gets /dev/null as input unless told otherwise
	dbclient -i "$KEY" -p "$PORT" -K 15 -I 120 "root@$HOST" "$*" <&3 &
	p=$!; ( sleep "$tmo"; kill "$p" 2>/dev/null ) </dev/null >/dev/null 2>&1 7>&- & w=$!   # timer must not hold files or the lock open
	wait "$p"; rc=$?; kill "$w" 2>/dev/null; return $rc
}
fsize() { ls -ln "$1" 2>/dev/null | awk '{print $5}'; }   # busybox here has no stat
hex() { printf '%s' "$1" | hexdump -ve '1/1 "%02x"'; }

# phone hotspot uplink? (iPhone hotspots hand out 172.20.10.x; names give the others away)
on_phone() {
	local st ip
	[ "$(cat /tmp/tesla-wan/active 2>/dev/null)" = starlink ] && return 1   # Ethernet uplink carries the traffic
	st=$(jsonfilter -q -i /var/run/travelmate/travelmate.runtime.json -e '@.data.station_id')
	ip=$(ifstatus trm_wwan 2>/dev/null | jsonfilter -q -e '@["ipv4-address"][0].address')
	case "$ip" in 172.20.10.*) return 0 ;; esac
	echo "$st" | grep -qiE "${PHONE_HOTSPOT_MATCH:-iphone|android|pixel|galaxy|hotspot}"
}

flush_outbox() {
	local f id r
	for f in $(ls "$S"/outbox/*.json 2>/dev/null); do
		r=$(TMO=30 tower submit < "$f") || { echo unreachable > "$T/reason"; return 1; }
		case "$r" in *'"ok":true'*) rm -f "$f" ;; *) echo "$r" > "${f%.json}.err"; mv -f "$f" "${f%.json}.rejected" ;; esac
	done
	return 0
}

refresh_status() {
	TMO=20 tower status > "$T/status.tmp" 2>/dev/null && [ -s "$T/status.tmp" ] && mv -f "$T/status.tmp" "$T/status.json" && { date +%s > "$T/status.at"; echo ok > "$T/reason"; return 0; }
	echo unreachable > "$T/reason"; return 1
}

# Catalogue (about 200 KB gzipped): ask the tower for the difference from the version we hold.
# refresh_catalog [full]   full: ignore our copy and fetch everything (weekly, Wi-Fi only)
# On phone data only "same" or a diff is accepted, never the whole file.
refresh_catalog() {
	local v="" mode="" rc=1
	[ "${1:-}" = full ] || v=$(zcat "$S/catalog.json.gz" 2>/dev/null | jsonfilter -q -e '@.v')
	on_phone && mode=nofull
	TMO=60 tower catalog "${v:-none}" $mode > "$T/catalog.tmp" 2>/dev/null && gzip -t "$T/catalog.tmp" 2>/dev/null \
		&& zcat "$T/catalog.tmp" > "$T/catalog.new" || { rm -f "$T/catalog.tmp" "$T/catalog.new"; return 1; }
	if jsonfilter -q -i "$T/catalog.new" -e '@.same' >/dev/null; then
		touch "$S/catalog.json.gz"; rc=0
	elif jsonfilter -q -i "$T/catalog.new" -e '@.stale' >/dev/null; then
		rc=1
	elif jsonfilter -q -i "$T/catalog.new" -e '@.base' >/dev/null; then
		cat > "$T/catpatch.uc" <<'EOF'
import { readfile, writefile } from 'fs';
let cat = json(readfile(ARGV[0])), d = json(readfile(ARGV[1]));
if (cat.v != d.base) exit(2);
function sk(s) { return s.t + '|' + (s.y == null ? 'null' : s.y); }
function mk(m) { return m.t; }
function skey(x) { return replace(lc(x.t), /^the /, ''); }
function apply(list, dd, kf) {
	let del = {}, set = {}, out = [];
	for (let k in dd.del) del[k] = true;
	for (let x in dd.set) set[kf(x)] = x;
	for (let x in list) {
		let k = kf(x);
		if (del[k]) continue;
		if (set[k]) { push(out, set[k]); delete set[k]; } else push(out, x);
	}
	for (let k in set) push(out, set[k]);
	return sort(out, (a, b) => { let p = skey(a), q = skey(b); return p < q ? -1 : (p > q ? 1 : 0); });
}
cat.shows = apply(cat.shows, d.shows, sk);
cat.movies = apply(cat.movies, d.movies, mk);
cat.v = d.v; cat.built = d.built;
writefile(ARGV[2], sprintf('%J', cat));
EOF
		zcat "$S/catalog.json.gz" > "$T/catalog.old" \
			&& ucode "$T/catpatch.uc" "$T/catalog.old" "$T/catalog.new" "$T/catalog.out" \
			&& gzip -9 -c "$T/catalog.out" > "$T/catalog.gz" && mv -f "$T/catalog.gz" "$S/catalog.json.gz" && rc=0
		logger -t tesla "catalogue diff $(fsize "$T/catalog.tmp") bytes, applied rc=$rc"
	else
		mv -f "$T/catalog.tmp" "$S/catalog.json.gz" && date +%s > "$S/catalog.full" && rc=0
	fi
	rm -f "$T"/catalog.tmp "$T"/catalog.new "$T"/catalog.old "$T"/catalog.out "$T"/catalog.gz
	return $rc
}

# copy finished files to the SSD, resuming partial downloads
deliver() {
	local list mp id rel cell p size part have changed=0 phone=0 lastrel="" lastid="" ok=1
	TMO=30 tower ready > "$T/ready.tsv" 2>/dev/null || return 1
	[ -s "$T/ready.tsv" ] || { rm -f "$T/downloading"; return 0; }
	on_phone && phone=1
	mp=$(readlink /www/tesla/media); [ -d "$mp" ] || return 1
	mount -o remount,rw "$mp" || return 1
	# finish one converted file (all its parts) before telling the tower it can delete its copy
	finish() {
		[ -n "$lastrel" ] && [ "$ok" = 1 ] && TMO=20 tower delivered "$lastid" "$(hex "$lastrel")" >/dev/null && changed=1
	}
	while IFS="$(printf '\t')" read -r id rel cell p size; do
		if [ "$rel" != "$lastrel" ]; then finish; lastrel=$rel; lastid=$id; ok=1; fi
		if [ "$phone" = 1 ] && [ "$cell" != true ] && [ ! -f "$S/cell/$id" ]; then ok=0; continue; fi
		[ -f "$mp/$p" ] && [ "$(fsize "$mp/$p")" = "$size" ] && continue
		# room for it plus 2 GB headroom?
		[ "$(df -k "$mp" | awk 'NR==2{print $4}')" -gt $(( size / 1024 + 2097152 )) ] || { echo "SSD full" > "$T/reason"; ok=0; continue; }
		mkdir -p "$(dirname "$mp/$p")"; part="$mp/$p.part"
		have=$(fsize "$part"); have=${have:-0}
		[ "$have" -gt "$size" ] && { rm -f "$part"; have=0; }
		echo "$rel" > "$T/downloading"
		# foreground: a stalled transfer ends through the 120 s idle timeout; the next run resumes it
		dbclient -i "$KEY" -p "$PORT" -K 15 -I 120 "root@$HOST" "fetch $(hex "$p") $have" >> "$part" </dev/null
		if [ "$(fsize "$part")" = "$size" ]; then mv -f "$part" "$mp/$p"; else ok=0; fi
	done < "$T/ready.tsv"
	finish
	sync; mount -o remount,ro "$mp"
	rm -f "$T/downloading"
	[ "$changed" = 1 ] && /usr/bin/tesla-mount
	return 0
}

sync_all() {
	exec 7>"$T/sync.lock"; flock -n 7 || return 0
	flush_outbox && refresh_status && deliver && refresh_status
	# catalogue: check every 12 h (a diff, usually a few KB, so phone data is fine too);
	# once a week on Wi-Fi fetch it whole, in case a diff was ever applied wrongly
	if [ ! -s "$S/catalog.json.gz" ]; then refresh_catalog
	elif ! on_phone && [ $(( $(date +%s) - $(cat "$S/catalog.full" 2>/dev/null || echo 0) )) -gt 604800 ]; then refresh_catalog full
	elif [ -n "$(find "$S/catalog.json.gz" -mmin +720)" ]; then refresh_catalog; fi
}

[ "$1" = sync ] && { sync_all; exit 0; }
[ "$1" = onphone ] && { on_phone; exit $?; }   # used by tesla-adblock
[ "$1" = home ] && { rm -f "$T/tower_host"; pick_host; sed -n "2,3p" "$T/tower_host"; exit 0; }   # uplink hotplug / manual check

# ---------------------------------------------------------------- CGI
reply() { printf 'Content-Type: application/json\r\nCache-Control: no-store\r\n\r\n%s' "$1"; exit 0; }
arg() { local v; v=$(echo "$QUERY_STRING" | tr '&' '\n' | sed -n "s/^$1=//p" | head -1 | sed 's/+/ /g; s/%\([0-9A-Fa-f][0-9A-Fa-f]\)/\\x\1/g'); printf '%b' "$v"; }
kick() { ( trap '' HUP; sync_all ) >/dev/null 2>&1 & }
A=$(arg a)

case "$REQUEST_METHOD:$A" in
GET:catalog)
	[ -s "$S/catalog.json.gz" ] || refresh_catalog
	[ -s "$S/catalog.json.gz" ] || reply '{"ok":false,"msg":"The tower has not been reached yet, so there is no library list. Try again when the car has internet."}'
	printf 'Content-Type: application/json\r\nContent-Encoding: gzip\r\nCache-Control: no-store\r\n\r\n'
	cat "$S/catalog.json.gz"; exit 0 ;;
GET:status)
	age=$(( $(date +%s) - $(cat "$T/status.at" 2>/dev/null || echo 0) ))
	[ "$age" -gt 60 ] && kick
	out=""; for f in $(ls "$S"/outbox/*.json 2>/dev/null); do out="$out${out:+,}$(cat "$f")"; done
	rej=""; for f in $(ls "$S"/outbox/*.rejected 2>/dev/null); do rej="$rej${rej:+,}{\"req\":$(cat "$f"),\"err\":$(cat "${f%.rejected}.err" 2>/dev/null || echo null)}"; done
	cells=""; for f in $(ls "$S"/cell/ 2>/dev/null); do cells="$cells${cells:+,}\"$f\""; done
	on_phone && ph=true || ph=false
	reply "{\"ok\":true,\"tower\":$(cat "$T/status.json" 2>/dev/null || echo null),\"tower_age\":$age,\"reason\":\"$(cat "$T/reason" 2>/dev/null)\",\"outbox\":[$out],\"rejected\":[$rej],\"cell\":[$cells],\"phone\":$ph,\"downloading\":\"$(sed 's/"/\\"/g' "$T/downloading" 2>/dev/null)\"}" ;;
esac

[ "$REQUEST_METHOD" = POST ] || reply '{"ok":false,"msg":"bad request"}'
id=$(arg id); case "$id" in *[!A-Za-z0-9_-]*) reply '{"ok":false,"msg":"bad id"}' ;; esac

case "$A" in
submit)
	len=${CONTENT_LENGTH:-0}
	[ "$len" -gt 0 ] && [ "$len" -le 262144 ] || reply '{"ok":false,"msg":"bad size"}'
	id="r$(date +%s)$(hexdump -n3 -ve '1/1 "%02x"' /dev/urandom)"
	body=$(head -c "$len")
	prio=$(echo "$body" | jsonfilter -q -e '@.prio'); case "$prio" in urgent|regular) ;; *) reply '{"ok":false,"msg":"bad priority"}' ;; esac
	# rebuild the request with our own id, keep only the fields the tower understands
	label=$(echo "$body" | jsonfilter -q -e '@.label' | head -c 120 | sed 's/\\/\\\\/g; s/"/\\"/g')
	cellv=$(echo "$body" | jsonfilter -q -e '@.cell'); [ "$cellv" = true ] || cellv=false
	srcs=$(echo "$body" | jsonfilter -q -e '@.srcs[*]' | head -n 500 | sed 's/\\/\\\\/g; s/"/\\"/g; s/.*/"&"/' | tr '\n' ',' | sed 's/,$//')
	[ -n "$srcs" ] || reply '{"ok":false,"msg":"nothing selected"}'
	printf '{"id":"%s","prio":"%s","label":"%s","cell":%s,"ts":%s,"srcs":[%s]}' "$id" "$prio" "$label" "$cellv" "$(date +%s)" "$srcs" > "$S/outbox/$id.json"
	[ "$cellv" = true ] && touch "$S/cell/$id"
	kick
	reply "{\"ok\":true,\"id\":\"$id\"}" ;;
cancel)
	if [ -f "$S/outbox/$id.json" ]; then rm -f "$S/outbox/$id.json"; reply '{"ok":true,"msg":"cancelled"}'; fi
	if [ -f "$S/outbox/$id.rejected" ]; then rm -f "$S/outbox/$id.rejected" "$S/outbox/$id.err"; reply '{"ok":true,"msg":"removed"}'; fi
	r=$(TMO=15 tower cancel "$id") || reply '{"ok":false,"msg":"The tower is not reachable right now"}'
	refresh_status; reply "$r" ;;
prio)
	p=$(arg p); case "$p" in urgent|regular) ;; *) reply '{"ok":false,"msg":"bad priority"}' ;; esac
	if [ -f "$S/outbox/$id.json" ]; then sed -i "s/\"prio\":\"[a-z]*\"/\"prio\":\"$p\"/" "$S/outbox/$id.json"; reply '{"ok":true}'; fi
	r=$(TMO=15 tower prio "$id" "$p") || reply '{"ok":false,"msg":"The tower is not reachable right now"}'
	refresh_status; reply "$r" ;;
cell)
	[ -n "$id" ] && touch "$S/cell/$id"; kick; reply '{"ok":true}' ;;
sync)
	kick; reply '{"ok":true}' ;;
esac
reply '{"ok":false,"msg":"unknown action"}'

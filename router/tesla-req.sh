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

# run the tower API: tower <command...>  (stdin passes through); gives up after $TMO seconds
tower() {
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

refresh_catalog() {
	TMO=60 tower catalog > "$T/catalog.tmp" 2>/dev/null && gzip -t "$T/catalog.tmp" 2>/dev/null && mv -f "$T/catalog.tmp" "$S/catalog.json.gz"
	rm -f "$T/catalog.tmp"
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
	# catalogue: refresh when older than 12 h (about 200 KB), only over Wi-Fi unless we have none
	if [ ! -s "$S/catalog.json.gz" ] || { ! on_phone && [ -n "$(find "$S/catalog.json.gz" -mmin +720)" ]; }; then refresh_catalog; fi
}

[ "$1" = sync ] && { sync_all; exit 0; }
[ "$1" = onphone ] && { on_phone; exit $?; }   # used by tesla-adblock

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

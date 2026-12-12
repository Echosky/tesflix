#!/bin/sh
# rpcd plugin "tesla.travel": the router side of Flux's Travel page. Installed to
# /usr/libexec/rpcd/tesla.travel by router-fix.sh. It manages travelmate's Wi-Fi uplinks
# (phone hotspot, hotel/café Wi-Fi): status, scan, join, priority, forget, MAC clone,
# a one-off captive-portal check, and a few options. Wi-Fi passwords are never returned.

. /lib/functions.sh
. /usr/share/libubox/jshn.sh

TAB="$(printf '\t')"
RT=/var/run/travelmate/travelmate.runtime.json

ok()   { json_init; json_add_boolean ok 1; [ -n "$1" ] && json_add_string msg "$1"; json_dump; }
fail() { json_init; json_add_boolean ok 0; json_add_string msg "$1"; json_dump; exit 0; }

valid_mac() { echo "$1" | grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$'; }

# radio -> its AP interface (scans run on the AP interface, which is always up)
ap_if() { ubus call network.wireless status | jsonfilter -e "@.$1.interfaces[@.config.mode=\"ap\"].ifname" | head -1; }

# all travelmate station sections, in priority order
STAS=""
collect_sta() { [ "$(uci -q get wireless.$1.mode)" = sta ] && [ "$(uci -q get wireless.$1.network)" = trm_wwan ] && STAS="$STAS $1"; }
load_stas() { STAS=""; config_load wireless; config_foreach collect_sta wifi-iface; }

# travelmate uplink section for radio+ssid (created when missing)
uplink_cfg() {
	local i=0 dev="$1" ssid="$2"
	while uci -q get travelmate.@uplink[$i] >/dev/null; do
		[ "$(uci -q get travelmate.@uplink[$i].device)" = "$dev" ] && [ "$(uci -q get travelmate.@uplink[$i].ssid)" = "$ssid" ] && { echo "@uplink[$i]"; return; }
		i=$((i + 1))
	done
	local s; s="$(uci add travelmate uplink)"
	uci set travelmate.$s.device="$dev"; uci set travelmate.$s.ssid="$ssid"; uci set travelmate.$s.enabled=1
	echo "$s"
}

# move every station section of $1 (ssid) in front of the other stations
make_first() {
	load_stas
	local first pos s idx=0 n=0
	first="$(echo $STAS | awk '{print $1}')"
	# index of the first station section among all wireless sections
	for s in $(uci show wireless | sed -n 's/^wireless\.\([^.=]*\)=.*/\1/p'); do
		[ "$s" = "$first" ] && pos=$idx
		idx=$((idx + 1))
	done
	[ -n "$pos" ] || return
	for s in $STAS; do
		[ "$(uci -q get wireless.$s.ssid)" = "$1" ] || continue
		uci reorder wireless.$s=$((pos + n)); n=$((n + 1))
	done
}

# drop the current uplink and let travelmate connect again, highest priority first
switch_now() {
	load_stas
	local s
	for s in $STAS; do uci set wireless.$s.disabled=1; done
	if [ -n "$1" ]; then   # make sure travelmate lists it, and re-arm it if retries disabled it
		for s in $STAS; do [ "$(uci -q get wireless.$s.ssid)" = "$1" ] && uplink_cfg "$(uci -q get wireless.$s.device)" "$1" >/dev/null; done
		local i=0
		while uci -q get travelmate.@uplink[$i] >/dev/null; do
			[ "$(uci -q get travelmate.@uplink[$i].ssid)" = "$1" ] && uci set travelmate.@uplink[$i].enabled=1
			i=$((i + 1))
		done
	fi
	uci commit wireless; uci commit travelmate
	( sleep 1; /etc/init.d/travelmate restart ) >/dev/null 2>&1 &
}

m_status() {
	json_init
	json_add_string state "$(jsonfilter -q -i $RT -e '@.data.travelmate_status')"
	json_add_string station "$(jsonfilter -q -i $RT -e '@.data.station_id')"
	json_add_string station_mac "$(jsonfilter -q -i $RT -e '@.data.station_mac')"
	json_add_string wan_ip "$(ifstatus trm_wwan 2>/dev/null | jsonfilter -q -e '@["ipv4-address"][0].address')"
	local d sig
	for d in $(ls /sys/class/net | grep -- '-sta'); do
		sig="$(iwinfo "$d" info 2>/dev/null | awk '/Signal:/{print $2; exit}')"
		[ -n "$sig" ] && [ "$sig" != unknown ] && { json_add_string signal "$sig"; break; }
	done
	json_add_boolean proactive "$(uci -q get travelmate.global.trm_proactive || echo 0)"
	json_add_boolean randomize "$(uci -q get travelmate.global.trm_randomize || echo 0)"
	case "$(uci -q get uhttpd.main.index_page)" in flux-home.html*) json_add_boolean flux_default 1 ;; *) json_add_boolean flux_default 0 ;; esac
	load_stas
	json_add_array uplinks
	local s ssid i up tst tsid
	# "connected" only when travelmate says so: an enabled section may still be failing to connect
	tst="$(jsonfilter -q -i /var/run/travelmate/travelmate.runtime.json -e '@.data.travelmate_status')"
	tsid="$(jsonfilter -q -i /var/run/travelmate/travelmate.runtime.json -e '@.data.station_id')"
	for s in $STAS; do
		ssid="$(uci -q get wireless.$s.ssid)"
		json_add_object
		json_add_string section "$s"
		json_add_string ssid "$ssid"
		json_add_string radio "$(uci -q get wireless.$s.device)"
		json_add_string encryption "$(uci -q get wireless.$s.encryption)"
		json_add_boolean active "$(case "$tst" in connected*) case "$tsid" in "$(uci -q get wireless.$s.device)/$ssid/"*) echo 1 ;; *) echo 0 ;; esac ;; *) echo 0 ;; esac)"
		# cloned MAC lives on the travelmate uplink section
		i=0; up=""
		while uci -q get travelmate.@uplink[$i] >/dev/null; do
			[ "$(uci -q get travelmate.@uplink[$i].ssid)" = "$ssid" ] && [ "$(uci -q get travelmate.@uplink[$i].device)" = "$(uci -q get wireless.$s.device)" ] && up="@uplink[$i]"
			i=$((i + 1))
		done
		json_add_string macaddr "$([ -n "$up" ] && uci -q get travelmate.$up.macaddr)"
		json_close_object
	done
	json_close_array
	json_add_array clients
	local ts mac ip name rest
	while read -r ts mac ip name rest; do
		json_add_object; json_add_string mac "$mac"; json_add_string ip "$ip"; json_add_string name "$name"; json_close_object
	done < /tmp/dhcp.leases
	json_close_array
	json_dump
}

m_scan() {
	json_init
	json_add_array networks
	local radio dev band
	for radio in $(uci show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		dev="$(ap_if "$radio")"; [ -n "$dev" ] || continue
		band="$(uci -q get wireless.$radio.band)"
		iwinfo "$dev" scan 2>/dev/null | awk -v T="$TAB" '
			function out() { if (b != "" && s != "") print b T s T (sig==""?-100:sig) T (ch==""?"-":ch) T (enc==""?"none":enc) }
			/Address:/ { out(); b=$NF; s=""; sig=""; ch=""; enc="" }
			/ESSID:/   { s=$0; if (s ~ /"/) { sub(/^[^"]*"/, "", s); sub(/"[^"]*$/, "", s) } else s="" }
			/Channel:/ { for (i=1;i<=NF;i++) if ($i=="Channel:") ch=$(i+1) }
			/Signal:/  { sig=$2 }
			/Encryption:/ { enc=$0; sub(/^[^:]*: */, "", enc) }
			END { out() }' > /tmp/tesla-scan.$$
		while IFS="$TAB" read -r bssid ssid sig ch enc; do
			[ -n "$ssid" ] || continue
			own_ap "$ssid" && continue   # the car's own Wi-Fi
			json_add_object
			json_add_string ssid "$ssid"; json_add_string bssid "$bssid"; json_add_string radio "$radio"
			json_add_string band "$band"; json_add_int signal "${sig:--100}"; json_add_string channel "$ch"; json_add_string enc "$enc"
			json_close_object
		done < /tmp/tesla-scan.$$
		rm -f /tmp/tesla-scan.$$
	done
	json_close_array
	json_dump
}

own_ap() {   # is this SSID one the router itself broadcasts?
	local s
	for s in $(uci show wireless | sed -n "s/^wireless\.\([^.]*\)\.mode='ap'$/\1/p"); do
		[ "$(uci -q get wireless.$s.ssid)" = "$1" ] && return 0
	done
	return 1
}

# map iwinfo's encryption text to a wpa_supplicant encryption
enc_of() {
	case "$1" in
		none|"") echo none ;;
		*802.1X*|*EAP*) echo unsupported ;;
		*SAE*) case "$1" in *PSK*) echo sae-mixed ;; *) echo sae ;; esac ;;
		*) echo psk2 ;;
	esac
}

m_join() {
	local ssid key enc radios now e r s n=0
	json_load "$(cat)"
	json_get_var ssid ssid; json_get_var key key; json_get_var enc enc; json_get_var radios radios; json_get_var now now
	[ -n "$ssid" ] || fail "No network name"
	e="$(enc_of "$enc")"
	[ "$e" = unsupported ] && fail "This network needs a username login (WPA Enterprise), which isn't supported here"
	[ "$e" != none ] && [ ${#key} -lt 8 ] && fail "Password must be at least 8 characters"
	[ -n "$radios" ] || radios="$(uci show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p')"
	load_stas
	for r in $radios; do
		s=""
		for x in $STAS; do [ "$(uci -q get wireless.$x.ssid)" = "$ssid" ] && [ "$(uci -q get wireless.$x.device)" = "$r" ] && s=$x; done
		if [ -z "$s" ]; then
			n=0; while uci -q get wireless.trm_uplink$n >/dev/null; do n=$((n + 1)); done
			s=trm_uplink$n
			uci set wireless.$s=wifi-iface
			uci set wireless.$s.device="$r"; uci set wireless.$s.mode=sta; uci set wireless.$s.network=trm_wwan
			uci set wireless.$s.ssid="$ssid"; uci set wireless.$s.disabled=1
		fi
		uci set wireless.$s.encryption="$e"
		if [ "$e" = none ]; then uci -q delete wireless.$s.key; else uci set wireless.$s.key="$key"; fi
		up="$(uplink_cfg "$r" "$ssid")"; uci set travelmate.$up.enabled=1
		[ "$e" = none ] && uci set travelmate.$up.opensta=1
	done
	make_first "$ssid"
	if [ "$now" = 1 ]; then switch_now "$ssid"; else uci commit wireless; uci commit travelmate; fi
	ok "Saved $ssid"
}

m_prefer() {
	local ssid; json_load "$(cat)"; json_get_var ssid ssid
	[ -n "$ssid" ] || fail "No network name"
	make_first "$ssid"; switch_now "$ssid"
	ok "Switching to $ssid"
}

m_forget() {
	local ssid s i; json_load "$(cat)"; json_get_var ssid ssid
	[ -n "$ssid" ] || fail "No network name"
	load_stas
	for s in $STAS; do [ "$(uci -q get wireless.$s.ssid)" = "$ssid" ] && uci delete wireless.$s; done
	i=0
	while uci -q get travelmate.@uplink[$i] >/dev/null; do
		if [ "$(uci -q get travelmate.@uplink[$i].ssid)" = "$ssid" ]; then uci delete travelmate.@uplink[$i]; else i=$((i + 1)); fi
	done
	uci commit wireless; uci commit travelmate
	ok "Forgot $ssid"
}

m_setmac() {
	local ssid mac s up; json_load "$(cat)"; json_get_var ssid ssid; json_get_var mac mac
	[ -n "$ssid" ] || fail "No network name"
	mac="$(echo "$mac" | tr 'A-F-' 'a-f:')"
	[ -z "$mac" ] || valid_mac "$mac" || fail "That isn't a valid MAC address (like aa:bb:cc:dd:ee:ff)"
	load_stas
	for s in $STAS; do
		[ "$(uci -q get wireless.$s.ssid)" = "$ssid" ] || continue
		up="$(uplink_cfg "$(uci -q get wireless.$s.device)" "$ssid")"
		if [ -n "$mac" ]; then uci set travelmate.$up.macaddr="$mac"; uci set wireless.$s.macaddr="$mac"
		else uci -q delete travelmate.$up.macaddr; uci -q delete wireless.$s.macaddr; fi
	done
	make_first "$ssid"; switch_now "$ssid"
	ok "$([ -n "$mac" ] && echo "Using $mac on $ssid" || echo "Router's own MAC restored on $ssid")"
}

m_options() {
	local proactive randomize flux; json_load "$(cat)"
	json_get_var proactive proactive; json_get_var randomize randomize; json_get_var flux flux_default
	[ -n "$proactive" ] && uci set travelmate.global.trm_proactive="$proactive"
	[ -n "$randomize" ] && uci set travelmate.global.trm_randomize="$randomize"
	uci commit travelmate
	if [ -n "$flux" ]; then
		if [ "$flux" = 1 ]; then uci set uhttpd.main.index_page='flux-home.html'; else uci -q delete uhttpd.main.index_page; fi
		uci commit uhttpd; ( sleep 1; /etc/init.d/uhttpd reload ) >/dev/null 2>&1 &
	fi
	[ -n "$proactive$randomize" ] && ( sleep 1; /etc/init.d/travelmate restart ) >/dev/null 2>&1 &
	ok "Saved"
}

# one small request (~10 bytes) to see whether we are online or behind a hotel login page
m_check() {
	local body loc host
	body="$(curl -s -m 8 -D /tmp/tesla-portal.h http://detectportal.firefox.com/success.txt 2>/dev/null)"
	json_init
	if [ "$body" = success ]; then
		json_add_string result online
	else
		loc="$(awk 'tolower($1)=="location:"{print $2}' /tmp/tesla-portal.h 2>/dev/null | tr -d '\r' | head -1)"
		[ -n "$loc" ] || loc="$(echo "$body" | grep -oiE 'https?://[^"'"'"' <>]+' | head -1)"
		if [ -n "$loc" ] || [ -n "$body" ]; then
			json_add_string result portal
			json_add_string url "${loc:-http://detectportal.firefox.com/success.txt}"
			# hotel login pages often resolve to private addresses; let dnsmasq answer them
			host="$(echo "$loc" | sed -n 's#^[a-zA-Z]*://\([^/:]*\).*#\1#p')"
			if [ -n "$host" ] && ! echo "$host" | grep -qE '^[0-9.]+$' && ! uci -q get dhcp.@dnsmasq[0].rebind_domain | grep -qw "$host"; then
				uci add_list dhcp.@dnsmasq[0].rebind_domain="$host"; uci commit dhcp
				/etc/init.d/dnsmasq reload >/dev/null 2>&1
			fi
		else
			json_add_string result offline
		fi
	fi
	rm -f /tmp/tesla-portal.h
	json_dump
}

m_reconnect() { switch_now ""; ok "Reconnecting"; }

case "$1" in
	list)
		echo '{"status":{},"scan":{},"check":{},"reconnect":{},
		"join":{"ssid":"str","key":"str","enc":"str","radios":"str","now":true},
		"prefer":{"ssid":"str"},"forget":{"ssid":"str"},"setmac":{"ssid":"str","mac":"str"},
		"options":{"proactive":"str","randomize":"str","flux_default":"str"}}'
		;;
	call)
		case "$2" in
			status) m_status ;; scan) m_scan ;; check) m_check ;; reconnect) m_reconnect ;;
			join) m_join ;; prefer) m_prefer ;; forget) m_forget ;; setmac) m_setmac ;; options) m_options ;;
		esac
		;;
esac

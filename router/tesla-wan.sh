#!/bin/sh
# /usr/bin/tesla-wan: keep the car on the best uplink that actually reaches the internet (run by
# /etc/init.d/tesla-wan, installed by router-fix.sh).
#
# Uplinks, best first:
#   starlink  Ethernet WAN port (wan), e.g. a Starlink dish: plugged in and reaching the internet = used
#   wifi      the Wi-Fi uplink travelmate picked (trm_wwan): home Wi-Fi, the phone hotspot, a hotel
# Every 10 s each uplink that is up is pinged through its own device. It counts as down after 3 misses in a
# row and as back after 3 good answers in a row, so a few lost packets don't make it flap. The chosen uplink
# gets a default route with metric 1 (netifd's own routes are wan 10, trm_wwan 20), and the choice is in
# /tmp/tesla-wan/active, which tesla-req's phone-data check reads.
#
#   tesla-wan          run (the service)
#   tesla-wan status   print what each uplink looks like now

[ -f /etc/tesla/tesflix.conf ] && . /etc/tesla/tesflix.conf
D=/tmp/tesla-wan; mkdir -p "$D"
HOSTS=${WAN_CHECK_HOSTS:-1.1.1.1 8.8.8.8 9.9.9.9}
METRIC=1

ifjson() { ifstatus "$1" 2>/dev/null; }
is_up()  { [ "$(ifjson "$1" | jsonfilter -q -e '@.up')" = true ]; }
dev_of() { ifjson "$1" | jsonfilter -q -e '@.l3_device'; }
gw_of()  { ifjson "$1" | jsonfilter -q -e '@.route[@.target="0.0.0.0"].nexthop' | head -1; }
alive()  { local h; for h in $HOSTS; do ping -c1 -W2 -I "$1" "$h" >/dev/null 2>&1 && return 0; done; return 1; }
# health <iface>: update the 3-in-a-row counters, print up|down
health() {
	local i=$1 dev st ok bad
	st=$(cat "$D/$i.state" 2>/dev/null); ok=$(cat "$D/$i.ok" 2>/dev/null || echo 0); bad=$(cat "$D/$i.bad" 2>/dev/null || echo 0)
	dev=$(dev_of "$i")
	if is_up "$i" && [ -n "$dev" ] && [ -n "$(gw_of "$i")" ] && alive "$dev"; then
		ok=$((ok + 1)); bad=0; { [ -z "$st" ] || [ "$ok" -ge 3 ]; } && st=up
	else
		bad=$((bad + 1)); ok=0; { [ -z "$st" ] || [ "$bad" -ge 3 ] || ! is_up "$i"; } && st=down
	fi
	echo "$st" > "$D/$i.state"; echo "$ok" > "$D/$i.ok"; echo "$bad" > "$D/$i.bad"; echo "$st"
}

apply() {   # apply <name> <iface>
	local name=$1 i=$2 dev gw
	if [ -n "$i" ]; then
		dev=$(dev_of "$i"); gw=$(gw_of "$i")
		ip route replace default via "$gw" dev "$dev" metric $METRIC 2>/dev/null
	else
		while ip route del default metric $METRIC 2>/dev/null; do :; done
	fi
	# IPv6 comes only from the Ethernet WAN; keep it down unless that is the uplink in use
	if [ "$name" = starlink ]; then is_up wan6 || ifup wan6
	else is_up wan6 && ifdown wan6; fi
	if [ "$name" != "$(cat "$D/active" 2>/dev/null)" ]; then
		echo "$name" > "$D/active"
		logger -t tesla "uplink: $name$( [ -n "$i" ] && echo " ($(dev_of "$i"))")"
		( /usr/bin/tesla-req home >/dev/null 2>&1 & )   # re-check the direct path to the tower
	fi
}

once() {
	local name i pick="" pickname=none
	health trm_wwan >/dev/null; health wan >/dev/null
	for x in starlink:wan wifi:trm_wwan; do
		name=${x%%:*}; i=${x#*:}
		[ "$(cat "$D/$i.state")" = up ] && { pick=$i; pickname=$name; break; }
	done
	apply "$pickname" "$pick"
}

if [ "${1:-}" = status ]; then
	for i in wan trm_wwan; do
		printf '%-9s up=%-5s dev=%-10s state=%s\n' "$i" "$(is_up $i && echo yes || echo no)" "$(dev_of $i)" "$(cat "$D/$i.state" 2>/dev/null)"
	done
	echo "active: $(cat "$D/active" 2>/dev/null)"; ip route | grep '^default'
	exit 0
fi

while :; do once; sleep 10; done

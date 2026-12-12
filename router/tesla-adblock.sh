#!/bin/sh
# adblock-lean-plus wrapper for a router that reboots every drive and usually rides a phone hotspot.
# Installed as /usr/bin/tesla-adblock by router-fix.sh (adblock-lean's own boot start and cron are off).
#   boot   load the blocklist saved on flash at once (no download); refresh it only if the uplink isn't the phone
#   daily  refresh the lists (cron 05:00), skipped while on the phone hotspot
#   now    refresh regardless of the uplink
P=/etc/adblock-lean/persist; CS=abl-conf-script.01; SAVED=$P/$CS.saved
log() { logger -t tesla-adblock "$*"; }
refresh() {
	/etc/init.d/adblock-lean start >/tmp/tesla-adblock.log 2>&1 && [ -f /tmp/dnsmasq.d/$CS ] && cp -f /tmp/dnsmasq.d/$CS "$SAVED"
	log "lists refreshed: $(tail -n1 /tmp/tesla-adblock.log)"
}
uplink_ready() {   # wait up to $1 s for travelmate to connect
	local i=0
	while [ $i -lt "$1" ]; do
		jsonfilter -q -i /var/run/travelmate/travelmate.runtime.json -e '@.data.travelmate_status' | grep -q '^connected' && return 0
		ip -4 route show default | grep -qv trm_wwan && ip -4 route show default | grep -q . && return 0   # wired WAN
		sleep 5; i=$((i + 5))
	done
	return 1
}
case "$1" in
boot)
	if [ -s "$P/abl-blockset-01.gz" ] && [ -f "$SAVED" ]; then
		cp -f "$SAVED" /tmp/dnsmasq.d/$CS && /etc/init.d/dnsmasq restart && log "blocklist loaded from flash"
	fi
	if uplink_ready 180 && ! /usr/bin/tesla-req onphone; then refresh
	else log "on the phone hotspot (or offline): keeping the saved lists"; fi ;;
daily)
	if /usr/bin/tesla-req onphone; then log "daily refresh skipped: on the phone hotspot"; else refresh; fi ;;
now) refresh ;;
*) echo "usage: tesla-adblock boot|daily|now"; exit 1 ;;
esac

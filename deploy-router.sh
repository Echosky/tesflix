#!/bin/bash
# Push webapp updates to the Tesla router and rebuild its library.
# Usage: bash deploy-router.sh [ssh-host]   (default ROUTER_TS_SSH; use ROUTER_SSH on the car Wi-Fi/cable)
# Site settings come from tesflix.conf next to this script (copy tesflix.conf.example).
# Extra files to copy onto the SSD can be listed in FIX_FILES (paths relative to TeslaMedia).
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
[ -f "$D/tesflix.conf" ] || { echo "missing $D/tesflix.conf (copy tesflix.conf.example)"; exit 1; }
. "$D/tesflix.conf"
H=${1:-$ROUTER_TS_SSH}
W=$D/webapp
M=$PC_MEDIA
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=8 "$H")
FIX_FILES=()

"${SSH[@]}" true || { echo "router $H unreachable"; exit 1; }
"${SSH[@]}" mkdir -p /www/tesla /etc/tesla
# site settings: the whole file for the router scripts, and site.js for the home page
grep -v '^READECK_TOKEN=' "$D/tesflix.conf" | tr -d '\r' | "${SSH[@]}" 'cat > /etc/tesla/tesflix.conf'
js() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
printf 'window.SITE = { plexUrl: "%s", readeckUrl: "%s", copilotUrl: "%s", copilotName: "%s" };\n' "$(js "${PLEX_URL:-}")" "$(js "${READECK_URL:-}")" "$(js "${COPILOT_URL:-}")" "$(js "${COPILOT_NAME:-}")" | "${SSH[@]}" 'cat > /www/tesla/site.js'
echo "site settings copied"

# Genres/overviews from Radarr+Sonarr on the tower; keep the last meta.json if the tower is unreachable
python "$(dirname "$0")/meta.py" 2>&1 | grep -v "^\*\*" || echo "meta.py failed, using existing meta.json"
# logos and generated files are optional (not in the published repo): copy whichever exist
files=(); for f in meta.json index.html home.html admin.html intro.js scan.sh plex.jpg bloomberg.png readeck.png request.js player.js; do
  [ -f "$W/$f" ] && files+=("$W/$f"); done
scp -O -q -o BatchMode=yes "${files[@]}" "$H:/www/tesla/"
echo "webapp files copied"
# Flux plugins (only when Flux is installed); router-fix.sh registers them
for p in travel:flux-travel tesla-home:flux-home; do
  id=${p%%:*}; src=${p#*:}
  "${SSH[@]}" "[ -d /www/flux/plugins ] && mkdir -p /www/flux/plugins/$id && cat > /www/flux/plugins/$id/$id.js" < "$(dirname "$0")/router/$src.js" && echo "flux plugin $id copied"
done
# netui add-on: Settings > Travel and the Tesflix button (only when netui is installed); router-fix.sh adds the <script> tag
"${SSH[@]}" "[ -d /www/netui ] && cat > /www/netui/tesla-bar.js" < "$(dirname "$0")/router/netui-bar.js" && echo "netui buttons copied"

# Router config (updates API, DNS logging, nginx); safe to re-run
# Tesflix requests relay (router-fix.sh links it and adds the cron job)
tr -d '\r' < "$(dirname "$0")/router/tesla-req.sh" | "${SSH[@]}" 'mkdir -p /www/tesla-cgi/cgi-bin && cat > /www/tesla-cgi/cgi-bin/tesla-req' && echo "request relay copied"
tr -d '\r' < "$(dirname "$0")/router/tesla-adblock.sh" | "${SSH[@]}" 'cat > /usr/bin/tesla-adblock && chmod 755 /usr/bin/tesla-adblock' && echo "adblock wrapper copied"
# rpcd service behind Flux's Travel page (router-fix.sh sets permissions and reloads rpcd)
tr -d '\r' < "$(dirname "$0")/router/tesla-travel.sh" | "${SSH[@]}" 'cat > /usr/libexec/rpcd/tesla.travel' && echo "travel service copied"
tr -d '\r' < "$(dirname "$0")/router/tesla-wan.sh" | "${SSH[@]}" 'cat > /usr/bin/tesla-wan && chmod 755 /usr/bin/tesla-wan' && echo "uplink switcher copied"
tr -d '\r' < "$(dirname "$0")/router-fix.sh" | "${SSH[@]}" sh > /tmp/router-fix.log 2>&1 && echo "router config applied" || { echo "router-fix failed:"; tail -20 /tmp/router-fix.log; exit 1; }
"${SSH[@]}" 'wget -qO- http://127.0.0.1:8080/api/updates' && echo

if [ ${#FIX_FILES[@]} -gt 0 ]; then
  MP=$("${SSH[@]}" 'readlink /www/tesla/media')
  "${SSH[@]}" "mount -o remount,rw '$MP'"
  for f in "${FIX_FILES[@]}"; do
    "${SSH[@]}" "cat > '$MP/$f.tmp' && mv '$MP/$f.tmp' '$MP/$f'" < "$M/$f" && echo "updated on SSD: $f"
  done
  "${SSH[@]}" "sync; mount -o remount,ro '$MP'"
fi

"${SSH[@]}" '/usr/bin/tesla-mount; printf "library.json %s bytes, %s with subtitles\n" "$(wc -c < /www/tesla/library.json)" "$(grep -o "\"sub\":\"[^\"]" /www/tesla/library.json | wc -l)"'

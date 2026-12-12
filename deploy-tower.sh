#!/bin/bash
# Install or update the tower side (Unraid): request queue + GPU scheduler, and the batch job scripts.
# Usage: bash deploy-tower.sh        (settings from tesflix.conf next to this script)
#   /boot/config/tesla-req/   req.sh catalog.sh tworker.sh common.sh tesflix.conf   (survives reboots)
#   $OUTBOX/_job/             run.sh worker.sh pop.sh probe.sh common.sh            (batch pipeline)
#   cron                      req.sh sched every minute (Unraid dynamix cron file)
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
[ -f "$D/tesflix.conf" ] || { echo "missing $D/tesflix.conf (copy tesflix.conf.example)"; exit 1; }
. "$D/tesflix.conf"
T=/boot/config/tesla-req
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=8 "$TOWER_SSH")
put() { tr -d '\r' < "$1" | "${SSH[@]}" "cat > '$2'"; }

"${SSH[@]}" "mkdir -p $T '$OUTBOX/_job' '$OUTBOX/_req'"
grep -v '^READECK_TOKEN=' "$D/tesflix.conf" | tr -d '\r' | "${SSH[@]}" "cat > $T/tesflix.conf"
for f in req.sh catalog.sh tworker.sh; do put "$D/tower/$f" "$T/$f"; done
put "$D/common.sh" "$T/common.sh"
for f in run.sh worker.sh pop.sh probe.sh common.sh; do put "$D/$f" "$OUTBOX/_job/$f"; done
"${SSH[@]}" "chmod 755 $T/*.sh '$OUTBOX'/_job/*.sh
  echo '* * * * * bash $T/req.sh sched >/dev/null 2>&1' > /boot/config/plugins/dynamix/tesla-req.cron
  /usr/local/sbin/update_cron && bash $T/req.sh status | head -1"
echo "tower updated"

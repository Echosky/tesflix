#!/bin/bash
# Tower worker (inside lscr.io/linuxserver/ffmpeg). Usage: worker.sh <gpu> <id>. Pops queue head.
GPU=$1; W=$2; J=/out/_job; . $J/common.sh
log(){ echo "$(date '+%F %T') [tower w$W gpu$GPU] $*" >> $J/worker.log; }
INF=$J/inflight_w$W
while :; do
  if [ -s $INF ]; then line=$(cat $INF)        # resume what was in progress when interrupted
  else line=$(bash $J/pop.sh head); [ -z "$line" ] && { log "queue empty, exiting"; break; }; echo "$line" > $INF; fi
  IFS='|' read -r show vc ac res src dur size <<< "$line"
  rel=$(outrel "$show" "$src"); dst="/out/$rel"
  mkdir -p "$(dirname "$dst")"; t0=$(date +%s); ok=0
  for mode in gpu cpu; do
    convert "$src" "$dst" $mode $GPU $J/ffmpeg_w$W.log && mv -f "$dst.part" "$dst" && validate "$dst" "$dur" && { ok=1; break; }
    log "FAIL ($mode) $rel"; rm -f "$dst" "$dst.part"
  done
  if [ $ok = 1 ]; then ( flock 9; echo "$rel" >> $J/done.txt ) 9>$J/done.lock
    log "OK $(( $(date +%s)-t0 ))s $(du -m "$dst" | cut -f1)MB $rel"
  else ( flock 9; echo "$line" >> $J/failed.txt ) 9>$J/done.lock; fi
  rm -f $INF
done

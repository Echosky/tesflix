#!/bin/bash
# Tesflix request worker, runs inside lscr.io/linuxserver/ffmpeg (started by req.sh sched).
# Usage: tworker.sh <gpu> <worker-id>. Takes the head of /out/_req/work.txt (urgent first),
# converts with the same settings as the batch pipeline, makes the thumbnail and preview,
# and records "id<TAB>rel" in done.tsv or failed.tsv. Resumes its in-flight file after a restart.
GPU=$1; W=$2; R=/out/_req; . $R/common.sh
log(){ echo "$(date '+%F %T') [w$W gpu$GPU] $*" >> $R/req.log; }
INF=$R/inflight_w$W; idle=0
pop(){ ( flock 9; head -n1 $R/work.txt; sed -i 1d $R/work.txt ) 9>$R/work.lock; }
slug(){ printf '%s' "$1" | sed 's|/|__|g; s|\.mp4$||; s| |_|g'; }
while :; do
  if [ -s $INF ]; then line=$(cat $INF)
  else
    line=$(pop)
    if [ -z "$line" ]; then   # the scheduler may add work within a minute; wait before giving up
      idle=$((idle + 1)); [ $idle -gt 9 ] && { log "no more work, exiting"; break; }; sleep 10; continue
    fi
    echo "$line" > $INF
  fi
  idle=0
  IFS='|' read -r id src rel dur <<< "$line"
  # skip if another worker already has this file
  if grep -qsxF "$line" $R/inflight_w* 2>/dev/null && [ "$(grep -lsxF "$line" $R/inflight_w* | grep -v "$INF" | wc -l)" -gt 0 ]; then rm -f $INF; continue; fi
  dst="/out/$rel"; mkdir -p "$(dirname "$dst")"; t0=$(date +%s); ok=0
  ms=$(( $(fp -show_entries format=duration -of csv=p=0 "$src" | cut -d. -f1) * 1000 ))
  if [ "$ms" -gt 0 ]; then
    for mode in gpu cpu; do
      convert "$src" "$dst" $mode $GPU $R/ffmpeg_w$W.log && mv -f "$dst.part" "$dst" && validate "$dst" "$ms" && { ok=1; break; }
      log "FAIL ($mode) $rel"; rm -f "$dst" "$dst.part"
    done
  else log "cannot read source $src"; fi
  if [ $ok = 1 ]; then
    s=$(slug "$rel"); d=$((ms / 1000)); mkdir -p /out/_assets/thumbs /out/_assets/previews
    ffmpeg -nostdin -hide_banner -loglevel error -y -ss $((d * 35 / 100)) -i "$dst" -vframes 1 -s 400x225 -q:v 4 "/out/_assets/thumbs/$s.jpg" 2>/dev/null
    ffmpeg -nostdin -hide_banner -loglevel error -y -ss $((d * 45 / 100)) -i "$dst" -t 12 -c copy -movflags +faststart "/out/_assets/previews/$s.mp4" 2>/dev/null
    ( flock 9; printf '%s\t%s\n' "$id" "$rel" >> $R/done.tsv ) 9>$R/done.lock
    log "OK $(( $(date +%s) - t0 ))s $(du -m "$dst" | cut -f1)MB $rel"
  else ( flock 9; printf '%s\t%s\n' "$id" "$rel" >> $R/failed.tsv ) 9>$R/done.lock; fi
  rm -f $INF
done

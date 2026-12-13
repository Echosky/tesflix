#!/bin/bash
# PC side (Git Bash). Two loops:
#   encode: pop from the queue TAIL, fetch source from tower, NVENC on the 3090, validate, file into TeslaMedia
#   pull:   copy tower-converted files to TeslaMedia, verify size + duration, then delete the tower copy
# Resumable: in-flight items are remembered and redone; finished items are skipped.
export PATH="$PATH:$(cygpath -u "$LOCALAPPDATA")/Microsoft/WinGet/Links"
. "$(dirname "$0")/tesflix.conf"
OUT=$PC_MEDIA; WK=$PC_WORK; ST=$OUT/_state; TJ=$OUTBOX/_job
mkdir -p "$OUT" "$WK" "$ST"; . "$(dirname "$0")/common.sh"
log(){ echo "$(date '+%F %T') [$1] $2" >> "$ST/pc.log"; }
q(){ printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }   # single-quote for remote shell
R(){ ssh -n -o BatchMode=yes -o ServerAliveInterval=15 "$TOWER_SSH" "$@"; }   # -n: don't eat loop stdin

encode_loop(){
  local INF=$ST/inflight_pc line show vc ac res src dur size rel dst lsrc t0 ok
  while :; do
    if [ -s "$INF" ]; then line=$(cat "$INF")
    else line=$(R "bash $TJ/pop.sh tail" | tr -d '\r'); [ -z "$line" ] && { log enc "queue empty"; break; }; echo "$line" > "$INF"; fi
    IFS='|' read -r show vc ac res src dur size <<< "$line"
    rel=$(outrel "$show" "$src"); dst="$OUT/$rel"; mkdir -p "$(dirname "$dst")"
    if grep -qxF "$rel" "$ST/have.txt" 2>/dev/null && [ -f "$dst" ]; then rm -f "$INF"; continue; fi
    lsrc="$WK/src.${src##*.}"; t0=$(date +%s); ok=0
    for try in 1 2 3; do   # fetch source (retries cover Wi-Fi hiccups)
      R "cat $(q "$MEDIA_ROOT/${src#/data/}")" > "$lsrc" && [ "$(stat -c%s "$lsrc")" = "$size" ] && break
      log enc "fetch retry $try $rel"; sleep 5
    done
    for mode in gpu cpu; do
      convert "$(cygpath -m "$lsrc")" "$(cygpath -m "$dst")" $mode 0 "$(cygpath -m "$ST/ffmpeg_pc.log")" \
        && mv -f "$dst.part" "$dst" && validate "$(cygpath -m "$dst")" "$dur" && { ok=1; break; }
      log enc "FAIL ($mode) $rel"; rm -f "$dst" "$dst.part"
    done
    rm -f "$lsrc"
    if [ $ok = 1 ]; then echo "$rel" >> "$ST/have.txt"; log enc "OK $(( $(date +%s)-t0 ))s $(du -m "$dst" | cut -f1)MB $rel"
    else echo "$line" >> "$ST/failed_pc.txt"; fi
    rm -f "$INF"
  done
}

pull_loop(){
  local rel src dst rs vtt
  while :; do
    local fin; fin=$(R "[ -f $TJ/tower.finished ] && echo y")
    R "cat $TJ/done.txt 2>/dev/null" | tr -d '\r' > "$ST/tower_done.txt"
    while IFS= read -r rel; do
      [ -z "$rel" ] && continue; grep -qxF "$rel" "$ST/pulled.txt" 2>/dev/null && continue
      src="$OUTBOX/$rel"; dst="$OUT/$rel"; mkdir -p "$(dirname "$dst")"
      rs=$(R "stat -c%s $(q "$src")" | tr -d '\r')
      R "cat $(q "$src")" > "$dst.part" && [ "$(stat -c%s "$dst.part")" = "$rs" ] || { log pull "copy retry later $rel"; rm -f "$dst.part"; continue; }
      mv -f "$dst.part" "$dst"
      vtt="${src%.mp4}.en.vtt"; R "[ -s $(q "$vtt") ] && cat $(q "$vtt")" > "${dst%.mp4}.en.vtt"; [ -s "${dst%.mp4}.en.vtt" ] || rm -f "${dst%.mp4}.en.vtt"
      local d; d=$(fp -show_entries format=duration -of csv=p=0 "$(cygpath -m "$dst")" | cut -d. -f1)
      if [ -n "$d" ] && [ "$d" -gt 0 ]; then
        R "rm -f $(q "$src") $(q "$vtt")"          # verified here -> purge tower cache copy
        echo "$rel" >> "$ST/pulled.txt"; echo "$rel" >> "$ST/have.txt"; log pull "OK $(du -m "$dst" | cut -f1)MB $rel"
      else log pull "VERIFY FAIL $rel"; rm -f "$dst"; fi
    done < "$ST/tower_done.txt"
    [ "$fin" = y ] && [ "$(grep -cvxFf "$ST/pulled.txt" "$ST/tower_done.txt" 2>/dev/null)" = 0 ] && { log pull "all tower files pulled"; break; }
    sleep 60
  done
}

log main "start"
encode_loop & E=$!
pull_loop & P=$!
wait $E $P
n=$(find "$OUT" -name '*.mp4' | wc -l); g=$(du -sh "$OUT" | cut -f1)
log main "ALL DONE: $n files, $g in $OUT. failures: tower $(R "cat $TJ/failed.txt 2>/dev/null | wc -l"), pc $(cat "$ST/failed_pc.txt" 2>/dev/null | wc -l). 3090 miner resumes via GPU Gate after 15 min idle."
touch "$ST/ALL_DONE"

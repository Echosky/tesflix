#!/bin/bash
# Tower batch: GPU hand-off off, one NVENC worker per GPU, hand-off back on when the workers finish (or the job dies).
CONF=${TESFLIX_CONF:-/boot/config/tesla-req/tesflix.conf}; [ -f "$CONF" ] && . "$CONF"
O=${OUTBOX:-/mnt/cache/tesla_outbox}; J=$O/_job; MEDIA=${MEDIA_ROOT:-/mnt/user/media}
ts(){ date '+%F %T'; }
restart_miner(){ [ -n "${GPU_HANDOFF_SCRIPT:-}" ] || return 0; bash "$GPU_HANDOFF_SCRIPT" on >/dev/null 2>&1; sleep 5
  [ -z "${GPU_HANDOFF_CONTAINER:-}" ] || { [ "$(docker inspect -f '{{.State.Running}}' "$GPU_HANDOFF_CONTAINER" 2>/dev/null)" = true ] && echo "$(ts) GPU hand-off: $GPU_HANDOFF_CONTAINER back ON" || echo "$(ts) FAILED to restart $GPU_HANDOFF_CONTAINER"; }; }
trap 'restart_miner >> $J/run.log; docker rm -f tesla_ffmpeg >/dev/null 2>&1; touch $J/tower.finished' EXIT
rm -f $J/tower.finished
echo "$(ts) tower start: $(wc -l < $J/queue.txt) queued" >> $J/run.log
[ -n "${GPU_HANDOFF_SCRIPT:-}" ] && { bash "$GPU_HANDOFF_SCRIPT" off >/dev/null 2>&1; echo "$(ts) GPU hand-off: OFF" >> $J/run.log; }
docker rm -f tesla_ffmpeg >/dev/null 2>&1
docker run --rm --name tesla_ffmpeg --runtime=nvidia -e NVIDIA_VISIBLE_DEVICES=all -e NVIDIA_DRIVER_CAPABILITIES=all \
  -v "$MEDIA":/data:ro -v "$O":/out --entrypoint bash lscr.io/linuxserver/ffmpeg:latest \
  -c "$(for g in $(seq 0 $(( ${GPUS:-2} - 1 ))); do printf 'bash /out/_job/worker.sh %s %s & sleep 2; ' $g $((g+1)); done) wait"
echo "$(ts) tower workers finished: $(wc -l < $J/done.txt) converted on tower, $(cat $J/failed.txt 2>/dev/null | wc -l) failed" >> $J/run.log

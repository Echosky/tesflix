#!/bin/bash
# Atomically pop one line from the shared queue. Usage: pop.sh head|tail
CONF=${TESFLIX_CONF:-/boot/config/tesla-req/tesflix.conf}; [ -f "$CONF" ] && . "$CONF"
Q=${OUTBOX:-/mnt/cache/tesla_outbox}/_job/queue.txt; [ -d /out/_job ] && Q=/out/_job/queue.txt
(
  flock 9
  if [ "$1" = tail ]; then tail -n1 "$Q"; sed -i '$d' "$Q"; else head -n1 "$Q"; sed -i 1d "$Q"; fi
) 9>"${Q%/*}/queue.lock"

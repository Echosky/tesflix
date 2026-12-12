#!/bin/bash
# Probe media files and output queue-formatted lines.
# Usage: probe.sh /mnt/user/media "movies/Title" or "tv shows/Title"
# Output: title|vcodec|acodec|height|path|duration_ms|size_bytes  (one per file)
# Runs ffprobe via docker (lscr.io/linuxserver/ffmpeg) since Unraid has no native ffprobe.
MEDIA=${1:-/mnt/user/media}
REL=$2
DIR="$MEDIA/$REL"
[ -d "$DIR" ] || { echo "ERR: not found: $DIR" >&2; exit 1; }

title=$(basename "$REL")

# Build a script that runs inside the container where ffprobe is available
SCRIPT=$(cat <<'INNER'
MEDIA=/data
REL="$1"
title=$(basename "$REL")
DIR="$MEDIA/$REL"
find "$DIR" \( -name '*.mkv' -o -name '*.mp4' -o -name '*.avi' -o -name '*.ts' \) | sort | while IFS= read -r f; do
  vc=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 "$f" 2>/dev/null | head -1 | tr -d '\r')
  ac=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name -of csv=p=0 "$f" 2>/dev/null | head -1 | tr -d '\r')
  h=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of csv=p=0 "$f" 2>/dev/null | head -1 | tr -d '\r')
  dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f" 2>/dev/null | head -1 | tr -d '\r')
  dur_ms=$(echo "$dur" | awk '{printf "%d", $1 * 1000}')
  sz=$(stat -c%s "$f" 2>/dev/null)
  path="${f#/data/}"
  echo "${title}|${vc}|${ac}|${h}|/data/${path}|${dur_ms}|${sz}"
done
INNER
)

docker run --rm -v "$MEDIA:/data:ro" --entrypoint bash lscr.io/linuxserver/ffmpeg:latest -c "$SCRIPT" _ "$REL"

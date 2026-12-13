#!/bin/bash
# Generate thumbnails and preview clips for all media files.
# Usage: gen_assets.sh /path/to/TeslaMedia
# Outputs: thumbs/ and previews/ directories alongside the media
set -euo pipefail

MEDIA="${1:-.}"
FFMPEG="${FFMPEG:-ffmpeg}"
THUMB_DIR="$MEDIA/_assets/thumbs"
PREVIEW_DIR="$MEDIA/_assets/previews"
mkdir -p "$THUMB_DIR" "$PREVIEW_DIR"

fp(){ "$FFMPEG" -hide_banner -loglevel error "$@"; }
probe(){ ffprobe -v error "$@" | tr -d '\r'; }

gen_one(){
  local src="$1" relpath="$2"
  local slug=$(echo "$relpath" | sed 's|/|__|g; s|\.mp4$||; s| |_|g')
  local thumb="$THUMB_DIR/${slug}.jpg"
  local preview="$PREVIEW_DIR/${slug}.mp4"

  # Get duration in seconds
  local dur=$(probe -show_entries format=duration -of csv=p=0 "$src" | cut -d. -f1)
  [ -z "$dur" ] || [ "$dur" -lt 30 ] && { echo "SKIP (short) $relpath"; return; }

  # Thumbnail at 35% through (past intros, into action)
  local thumb_t=$(( dur * 35 / 100 ))
  if [ ! -f "$thumb" ]; then
    fp -ss "$thumb_t" -i "$src" -vframes 1 -s 400x225 -q:v 4 "$thumb" 2>/dev/null && \
      echo "THUMB $relpath" || echo "THUMB FAIL $relpath"
  fi

  # Preview clip: 12 seconds at 45% through (stream copy = instant, no re-encode)
  local preview_t=$(( dur * 45 / 100 ))
  if [ ! -f "$preview" ]; then
    fp -ss "$preview_t" -i "$src" -t 12 -c copy -movflags +faststart -y "$preview" 2>/dev/null && \
      echo "PREVIEW $relpath" || echo "PREVIEW FAIL $relpath"
  fi
}

count=0
total=$(find "$MEDIA" -name '*.mp4' ! -path '*/_assets/*' ! -path '*/_state/*' | wc -l)
echo "Generating assets for $total files..."

find "$MEDIA" -name '*.mp4' ! -path '*/_assets/*' ! -path '*/_state/*' -print0 | sort -z | while IFS= read -r -d '' f; do
  relpath="${f#$MEDIA/}"
  count=$((count + 1))
  printf '\r[%d/%d] ' "$count" "$total"
  gen_one "$f" "$relpath"
done
echo ""
echo "Done. Thumbs: $(ls "$THUMB_DIR" | wc -l), Previews: $(ls "$PREVIEW_DIR" | wc -l)"
echo "Size: thumbs $(du -sh "$THUMB_DIR" | cut -f1), previews $(du -sh "$PREVIEW_DIR" | cut -f1)"

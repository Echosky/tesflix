#!/bin/sh
# Scan the media directory and produce library.json for the web app.
# Runs on the router (busybox ash) or any POSIX shell.
# Usage: scan.sh /mnt/usb > /www/tesla/library.json
MEDIA="${1:-.}"

slug(){
  printf '%s' "$1" | sed 's|/|__|g; s|\.mp4$||; s| |_|g'
}

comma=""
echo '{"movies":['

for f in "$MEDIA"/movies/*/*.mp4; do
  [ -f "$f" ] || continue
  title=$(basename "$(dirname "$f")")
  path="${f#$MEDIA/}"
  size=$(ls -ln "$f" 2>/dev/null | awk '{print $5}'); size=${size:-0}
  sizeMB=$((size / 1048576))
  s=$(slug "$path")
  thumb="_assets/thumbs/${s}.jpg"
  preview="_assets/previews/${s}.mp4"
  [ -f "$MEDIA/$thumb" ] || thumb=""
  [ -f "$MEDIA/$preview" ] || preview=""
  sub="${path%.mp4}.en.vtt"
  [ -f "$MEDIA/$sub" ] || sub=""
  # Escape quotes
  title_e=$(printf '%s' "$title" | sed 's/"/\\"/g')
  printf '%s{"title":"%s","path":"%s","sizeMB":%d,"thumb":"%s","preview":"%s","sub":"%s"}' "$comma" "$title_e" "$path" "$sizeMB" "$thumb" "$preview" "$sub"
  comma=","
done

echo '],"shows":['
comma=""

for showdir in "$MEDIA/tv shows"/*/; do
  [ -d "$showdir" ] || continue
  show=$(basename "$showdir")
  show_e=$(printf '%s' "$show" | sed 's/"/\\"/g')
  printf '%s{"title":"%s","seasons":[' "$comma" "$show_e"
  comma=","
  scomma=""
  for sdir in "$showdir"Season*/; do
    [ -d "$sdir" ] || continue
    snum=$(basename "$sdir" | sed 's/Season //')
    printf '%s{"number":%s,"episodes":[' "$scomma" "$snum"
    scomma=","
    ecomma=""
    for ep in "$sdir"*.mp4; do
      [ -f "$ep" ] || continue
      fname=$(basename "$ep" .mp4)
      epnum=$(echo "$fname" | grep -oE 'S[0-9]+E[0-9]+' | head -1 | grep -oE 'E[0-9]+' | sed 's/E//;s/^0*//')
      epnum=${epnum:-0}
      eptitle=$(echo "$fname" | sed -n 's/.*S[0-9]*E[0-9]* - //p')
      [ -z "$eptitle" ] && eptitle="$fname"
      path="${ep#$MEDIA/}"
      size=$(ls -ln "$ep" 2>/dev/null | awk '{print $5}'); size=${size:-0}
      sizeMB=$((size / 1048576))
      s=$(slug "$path")
      thumb="_assets/thumbs/${s}.jpg"
      preview="_assets/previews/${s}.mp4"
      [ -f "$MEDIA/$thumb" ] || thumb=""
      [ -f "$MEDIA/$preview" ] || preview=""
      sub="${path%.mp4}.en.vtt"
      [ -f "$MEDIA/$sub" ] || sub=""
      eptitle=$(printf '%s' "$eptitle" | sed 's/"/\\"/g')
      printf '%s{"episode":%s,"title":"%s","path":"%s","sizeMB":%d,"thumb":"%s","preview":"%s","sub":"%s"}' "$ecomma" "$epnum" "$eptitle" "$path" "$sizeMB" "$thumb" "$preview" "$sub"
      ecomma=","
    done
    echo ']}'
  done
  echo ']}'
done

echo ']}'

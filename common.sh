#!/bin/bash
# Shared convert/validate for tower (Linux container) and PC (Git Bash + Windows ffmpeg).
# Quality: NVENC H.264 High, preset p6, tune hq, CQ 20 (VBR, cap 15 Mb/s), spatial+temporal AQ,
# 1080p max, HDR10/DV8.1 tone-mapped to SDR BT.709, English audio -> AAC 256k stereo, MP4 faststart.

fp(){ ffprobe -v error "$@" | tr -d '\r'; }

convert(){ # src dst mode(gpu|cpu) gpu_index errlog
  local src=$1 dst=$2 mode=$3 g=$4 err=$5 trc aidx sidx vf hw tm
  trc=$(fp -select_streams v:0 -show_entries stream=color_transfer -of csv=p=0 "$src")
  aidx=$(fp -select_streams a -show_entries stream_tags=language -of csv=p=0 "$src" | grep -n -m1 -iE '^(eng|en)$' | cut -d: -f1)
  aidx=$(( ${aidx:-1} - 1 ))
  # Lines are codec,forced,lang[,title]; prefer full English over a forced-only track
  local subs
  subs=$(fp -select_streams s -show_entries stream=codec_name:stream_disposition=forced:stream_tags=language -of csv=p=0 "$src")
  sidx=$(printf '%s\n' "$subs" | grep -n -m1 -iE '^(subrip|ass|ssa|mov_text|webvtt),0,(eng|en)(,|$)' | cut -d: -f1)
  [ -n "$sidx" ] || sidx=$(printf '%s\n' "$subs" | grep -n -m1 -iE '^(subrip|ass|ssa|mov_text|webvtt),[01],(eng|en)(,|$)' | cut -d: -f1)
  tm="zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=nv12"
  if [ "$mode" = gpu ]; then
    hw="-hwaccel cuda -hwaccel_device $g -hwaccel_output_format cuda"
    case "$trc" in smpte2084|arib-std-b67) vf="scale_cuda=w='min(1920,iw)':h=-2:format=p010le,hwdownload,format=p010le,$tm";;
                    *) vf="scale_cuda=w='min(1920,iw)':h=-2:format=nv12";; esac
  else
    hw=""
    case "$trc" in smpte2084|arib-std-b67) vf="scale=w='min(1920,iw)':h=-2,$tm";;
                    *) vf="scale=w='min(1920,iw)':h=-2,format=nv12";; esac
  fi
  local subout=()
  [ -n "$sidx" ] && subout=(-map 0:s:$((sidx-1)) -c:s webvtt "${dst%.mp4}.en.vtt")
  ffmpeg -nostdin -hide_banner -loglevel error -y $hw -i "$src" \
    -map 0:v:0 -map 0:a:$aidx -vf "$vf" \
    -c:v h264_nvenc -gpu "$g" -preset p6 -tune hq -profile:v high -rc vbr -cq 20 -b:v 0 -maxrate 15M -bufsize 30M \
    -spatial-aq 1 -temporal-aq 1 -rc-lookahead 32 -bf 3 -g 120 \
    -c:a aac -b:a 256k -ac 2 -map_metadata -1 -map_chapters -1 \
    -movflags +faststart -f mp4 "$dst.part" "${subout[@]}" 2>>"$err"
}

validate(){ # file expected_ms  -> h264+aac, duration within 3 s of source
  local d v a
  d=$(fp -show_entries format=duration -of csv=p=0 "$1" | cut -d. -f1)
  v=$(fp -select_streams v:0 -show_entries stream=codec_name -of default=nw=1:nk=1 "$1")   # csv adds a trailing comma when side data exists
  a=$(fp -select_streams a:0 -show_entries stream=codec_name -of default=nw=1:nk=1 "$1")
  [ "$v" = h264 ] && [ "$a" = aac ] && [ -n "$d" ] && [ $(( d - $2/1000 )) -ge -3 ] && [ $(( d - $2/1000 )) -le 3 ]
}

# Output path (relative): movies get a clean "Title/Title.mp4"; TV keeps its folder layout.
# Characters Windows can't store are replaced.
outrel(){ # show srcpath
  local show=$1 rel=${2#/data/} r
  case "$rel" in movies/*) r="movies/$show/$show.mp4";; *) r="${rel%.*}.mp4";; esac
  printf '%s' "$r" | sed 's/: / - /g; s/[:*?"<>|]/-/g'
}

#!/bin/bash
# Build the request catalogue for Tesflix's Request screen: every show/season/episode the tower
# has (from Sonarr's database, so no array disk is woken) and every movie folder.
# Output: $OUTBOX/_req/catalog.json(.gz)
#   {"built":epoch,
#    "shows":[{"t":"Show","y":2024,"s":[{"n":1,"e":[[ep,"Title","tv shows/Show/Season 1/file.mkv",bytes,seconds],...]}]}],
#    "movies":[{"t":"Folder Name","f":"movies/Folder Name/file.mkv","sz":bytes}]}
# Usage: catalog.sh [--if-stale]   (--if-stale: rebuild only when older than 1 h)
set -u
CONF=${TESFLIX_CONF:-/boot/config/tesla-req/tesflix.conf}; [ -f "$CONF" ] && . "$CONF"
R=${OUTBOX:-/mnt/cache/tesla_outbox}/_req; mkdir -p "$R"
SON=${SONARR_DB:?set SONARR_DB in tesflix.conf}
OUT=$R/catalog.json
if [ "${1:-}" = --if-stale ] && [ -s "$OUT.gz" ] && [ $(( $(date +%s) - $(stat -c %Y "$OUT.gz") )) -lt 3600 ]; then exit 0; fi

exec 9>"$R/catalog.lock"; flock -w 120 9 || exit 1

sqlite3 -readonly -json "$SON" "
  select s.Title t, s.Year y, s.Path p, e.SeasonNumber sn, e.EpisodeNumber en, coalesce(e.Title,'') et,
         f.RelativePath rp, f.Size sz, coalesce(json_extract(f.MediaInfo, '\$.runTime'), '') rt
  from Episodes e join EpisodeFiles f on f.Id = e.EpisodeFileId join Series s on s.Id = e.SeriesId
  where e.EpisodeFileId > 0 order by s.SortTitle, sn, en" > "$R/shows.raw.json" || exit 1

# movies: largest video file in each folder (the folder name is the title Tesflix uses)
find "${MEDIA_ROOT:-/mnt/user/media}/movies" -mindepth 2 -maxdepth 2 -type f \( -iname '*.mkv' -o -iname '*.mp4' -o -iname '*.avi' -o -iname '*.m4v' -o -iname '*.ts' \) \
  ! -iname '*sample*' -printf '%s\t%P\n' > "$R/movies.raw.tsv"

jq -c --rawfile mv "$R/movies.raw.tsv" '
  def secs: if . == "" or . == null then 0 else (split(":") | map(tonumber? // 0) | (.[0]*3600 + .[1]*60 + (.[2]|floor))) end;
  { built: now|floor,
    shows: (group_by(.p) | map({ t: .[0].t, y: .[0].y,
      s: (group_by(.sn) | map({ n: .[0].sn,
        e: (unique_by(.rp) | sort_by(.en) | map([ .en, .et, ("tv shows/" + (.p | sub("^/media/"; "")) + "/" + .rp), .sz, (.rt | secs) ])) })) }) | sort_by(.t | ascii_downcase | sub("^the "; ""))),
    movies: ($mv | split("\n") | map(select(length > 0) | split("\t") | { sz: (.[0]|tonumber), p: .[1] })
             | group_by(.p | split("/")[0]) | map(max_by(.sz) | { t: (.p | split("/")[0]), f: ("movies/" + .p), sz })
             | sort_by(.t | ascii_downcase | sub("^the "; ""))) }' "$R/shows.raw.json" > "$OUT.tmp" || exit 1

# Version: a fingerprint of the content (not the build time). The last 20 versions are kept in catver/ so the
# car router can ask for just the difference from the version it has (see "catalog" in req.sh).
V=$(jq -c 'del(.built)' "$OUT.tmp" | md5sum | cut -c1-32)
jq -c --arg v "$V" '. + {v: $v}' "$OUT.tmp" > "$OUT.tmp2" && mv -f "$OUT.tmp2" "$OUT.tmp" || exit 1
mkdir -p "$R/catver"
[ -s "$R/catver/$V.json" ] || jq -c 'del(.built)' "$OUT.tmp" > "$R/catver/$V.json"
touch "$R/catver/$V.json"; ls -t "$R"/catver/*.json | tail -n +21 | xargs -r rm -f

mv -f "$OUT.tmp" "$OUT"; gzip -9 -c "$OUT" > "$OUT.gz.tmp" && mv -f "$OUT.gz.tmp" "$OUT.gz"
echo "$V" > "$R/catalog.v"
rm -f "$R/shows.raw.json" "$R/movies.raw.tsv"

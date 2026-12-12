#!/bin/bash
# Tesflix requests on the tower: queue, API for the car router, and the GPU hand-off scheduler.
# Lives at /boot/config/tesla-req/req.sh.
#
#   req.sh api     forced command for the car router's SSH key (reads $SSH_ORIGINAL_COMMAND)
#   req.sh sched   cron, every minute: decide whether the 3060s mine or transcode
#   req.sh status  human-readable summary
#
# Two queues, each in the order the items were ticked in Tesflix:
#   urgent   the miner stops at once and urgent items are converted first
#   regular  converted in one daily batch at REG_HOUR (09:00, after quiet hours) or earlier if a
#            request would otherwise miss its 24 h promise; if the GPUs are already handed over
#            for urgent work, regular items ride along before the miner comes back.
# The miner is only restarted if it was running when we took the GPUs.
set -u
CONF=${TESFLIX_CONF:-/boot/config/tesla-req/tesflix.conf}; [ -f "$CONF" ] && . "$CONF"
O=${OUTBOX:-/mnt/cache/tesla_outbox}; R=$O/_req; D=$(dirname "$(readlink -f "$0")")
MEDIA=${MEDIA_ROOT:-/mnt/user/media}
MINE=${GPU_HANDOFF_SCRIPT:-}        # optional: whatever else uses the GPUs, called with off / on
REG_HOUR=${REG_HOUR:-9}             # daily batch start
SPEED=6                             # conservative: seconds of video converted per second, per GPU
GPUS=${GPUS:-2}
mkdir -p "$R/items" "$R/cancelled"; touch "$R/done.tsv" "$R/failed.tsv" "$R/delivered.tsv"

ts()  { date '+%F %T'; }
log() { echo "$(ts) $*" >> "$R/req.log"; tail -n 3000 "$R/req.log" > "$R/req.log.t" && mv -f "$R/req.log.t" "$R/req.log"; }
die() { echo "{\"ok\":false,\"msg\":\"$1\"}"; exit 0; }

hexdec() { [[ "$1" =~ ^([0-9a-f]{2})+$ ]] && printf "$(sed 's/../\\x&/g' <<<"$1")"; }   # paths travel hex-encoded
slug() { printf '%s' "$1" | sed 's|/|__|g; s|\.mp4$||; s| |_|g'; }
outrel() { # catalog path -> converted path (same rules as tools/tesla/common.sh)
	local rel=$1 r t
	case "$rel" in movies/*) t=${rel#movies/}; t=${t%%/*}; r="movies/$t/$t.mp4" ;; *) r="${rel%.*}.mp4" ;; esac
	# shows Sonarr keeps without season folders: Tesflix only lists episodes inside "Season N"
	if [[ "$r" =~ ^tv\ shows/[^/]+/[^/]+$ ]]; then
		t=$(grep -oiE 'S[0-9]+E[0-9]+' <<<"${r##*/}" | head -1 | sed -E 's/^[Ss]0*([0-9]+)[Ee].*/\1/')
		[ -n "$t" ] && r="${r%/*}/Season $t/${r##*/}"
	fi
	printf '%s' "$r" | sed 's/: / - /g; s/[:*?"<>|]/-/g'
}
deliverables() { # rel -> files the car needs (only those that exist)
	local rel=$1 s; s=$(slug "$rel")
	for f in "$rel" "${rel%.mp4}.en.vtt" "_assets/thumbs/$s.jpg" "_assets/previews/$s.mp4"; do
		[ -f "$O/$f" ] && printf '%s\t%s\n' "$f" "$(stat -c %s "$O/$f")"
	done
}
inflight() { cat "$R"/inflight_w* 2>/dev/null | cut -d'|' -f3; }
miner_mode() { [ -n "${GPU_HANDOFF_MODE_FILE:-}" ] && cat "$GPU_HANDOFF_MODE_FILE" 2>/dev/null || echo off; }
ffmpeg_running() { [ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" = true ]; }

# Every item with per-file state, as one JSON array
items_json() {
	local f
	ls "$R"/items/*.json >/dev/null 2>&1 || { echo '[]'; return; }
	jq -s -c --rawfile done "$R/done.tsv" --rawfile failed "$R/failed.tsv" --rawfile deliv "$R/delivered.tsv" --arg infl "$(inflight)" '
		def set($t): $t | split("\n") | map(select(length > 0) | split("\t") | .[0] + "\t" + .[1]) | map({(.): true}) | add // {};
		(set($done)) as $D | (set($failed)) as $F | (set($deliv)) as $V | ($infl | split("\n")) as $I |
		map(. as $it | .files |= map(. + { st: (if $V[$it.id + "\t" + .rel] then "delivered" elif $D[$it.id + "\t" + .rel] then "ready"
			elif $F[$it.id + "\t" + .rel] then "failed" elif (.rel as $r | any($I[]; . == $r)) then "converting" else "queued" end) }))
		| sort_by(.ts)' "$R"/items/*.json
}

# ---------------------------------------------------------------- API (car router)
api() {
	set -f; set -- ${SSH_ORIGINAL_COMMAND:-}; set +f
	case "${1:-}" in
	catalog)
		# rebuilding lists the movie folders; skip that during quiet hours unless we have nothing
		h=$(date +%H); if [ ! -s "$R/catalog.json.gz" ] || { [ "$h" -ge 8 ] && [ "$h" -lt 23 ]; }; then bash "$D/catalog.sh" --if-stale; fi
		# catalog [HAVE [nofull]]: HAVE is the version the router holds. Reply (always gzipped JSON):
		#   {"same":true}                      it is current
		#   {"base":HAVE,"v":..,"shows":{"set":[..],"del":[..]},"movies":{..}}   only what changed
		#   {"stale":true}                     no diff possible and nofull was asked (router is on phone data)
		#   the full catalogue                 otherwise
		local have=${2:-} mode=${3:-} cur
		cur=$(cat "$R/catalog.v" 2>/dev/null)
		if [[ "$have" =~ ^[0-9a-f]{32}$ ]] && [ "$have" = "$cur" ]; then
			echo '{"same":true}' | gzip -c
		elif [[ "$have" =~ ^[0-9a-f]{32}$ ]] && [ -s "$R/catver/$have.json" ] && [ -s "$R/catver/$cur.json" ]; then
			jq -n -c --slurpfile a "$R/catver/$have.json" --slurpfile b "$R/catver/$cur.json" \
			   --argjson built "$(jq '.built' "$R/catalog.json")" '
				def d(xs; ys; k):
					(xs | map({key: k, value: .}) | from_entries) as $o
					| (ys | map({key: k, value: .}) | from_entries) as $n
					| {set: [ys[] | select($o[k] != .)], del: [xs[] | k | select($n[.] == null)]};
				$a[0] as $o | $b[0] as $n
				| {base: $o.v, v: $n.v, built: $built,
				   shows: d($o.shows; $n.shows; .t + "|" + (.y | tostring)),
				   movies: d($o.movies; $n.movies; .t)}' | gzip -c
		elif [ "$mode" = nofull ]; then
			echo '{"stale":true}' | gzip -c
		else
			cat "$R/catalog.json.gz"
		fi ;;
	submit)
		local in id prio label cell
		in=$(head -c 262144)
		id=$(jq -r '.id // ""' <<<"$in"); prio=$(jq -r '.prio // ""' <<<"$in")
		[[ "$id" =~ ^[A-Za-z0-9_-]{6,40}$ ]] || die "bad id"
		[[ "$prio" =~ ^(urgent|regular)$ ]] || die "bad priority"
		[ -f "$R/items/$id.json" ] && { echo '{"ok":true,"msg":"already queued"}'; return; }
		# every requested path must be in the catalogue; attach output name and duration
		jq -c --arg id "$id" --arg prio "$prio" --slurpfile cat "$R/catalog.json" '
			($cat[0] | ([.shows[].s[].e[] | {key: .[2], value: .[4]}] + [.movies[] | {key: .f, value: 7200}]) | from_entries) as $ok |
			{ id: $id, prio: $prio, ts: (now|floor), label: ((.label // "") | tostring | .[0:120]), cell: (.cell == true),
			  files: [ .srcs[] | tostring | select($ok[.] != null) | { src: ("/data/" + .), cat: ., dur: $ok[.] } ] }' <<<"$in" > "$R/items/$id.tmp" || die "bad request"
		[ "$(jq '.files | length' "$R/items/$id.tmp")" -gt 0 ] || { rm -f "$R/items/$id.tmp"; die "nothing in the request matched the library"; }
		# output names, computed with the same rules as the batch pipeline
		local rels=() c
		while IFS= read -r c; do rels+=("$(outrel "$c")"); done < <(jq -r '.files[].cat' "$R/items/$id.tmp")
		printf '%s\n' "${rels[@]}" | jq -R . | jq -s -c --slurpfile it "$R/items/$id.tmp" '. as $r | $it[0] | .files |= [ to_entries[] | .value + { rel: $r[.key] } | del(.cat) ]' > "$R/items/$id.json"
		rm -f "$R/items/$id.tmp"
		log "request $prio $id: $(jq -r '.label' "$R/items/$id.json") ($(jq '.files|length' "$R/items/$id.json") files)"
		sched >/dev/null 2>&1 &
		echo '{"ok":true,"msg":"queued"}' ;;
	status)
		jq -n -c --argjson items "$(items_json)" --arg mode "$(miner_mode)" --arg handoff "$([ -f "$R/handoff" ] && echo 1)" \
			--argjson next "$(next_regular)" --argjson cpus "$GPUS" \
			'{ ok: true, now: (now|floor), miner: $mode, transcoding: ($handoff == "1"), next_regular: $next, items: $items }' ;;
	cancel)
		[[ "${2:-}" =~ ^[A-Za-z0-9_-]{6,40}$ ]] && [ -f "$R/items/$2.json" ] || die "unknown request"
		mv -f "$R/items/$2.json" "$R/cancelled/$2.json"; log "cancelled $2"
		echo '{"ok":true,"msg":"cancelled"}' ;;
	prio)
		[[ "${2:-}" =~ ^[A-Za-z0-9_-]{6,40}$ ]] && [ -f "$R/items/$2.json" ] || die "unknown request"
		[[ "${3:-}" =~ ^(urgent|regular)$ ]] || die "bad priority"
		jq -c --arg p "$3" '.prio = $p' "$R/items/$2.json" > "$R/items/$2.tmp" && mv -f "$R/items/$2.tmp" "$R/items/$2.json"
		log "moved $2 to $3"; sched >/dev/null 2>&1 &
		echo '{"ok":true}' ;;
	ready)   # id \t rel \t path \t size, for every converted file the car hasn't taken yet
		items_json | jq -r '.[] | .id as $id | .cell as $c | .files[] | select(.st == "ready") | [$id, .rel, ($c|tostring)] | @tsv' |
		while IFS=$'\t' read -r id rel cell; do deliverables "$rel" | while IFS=$'\t' read -r p s; do printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$rel" "$cell" "$p" "$s"; done; done ;;
	fetch)   # fetch <hex path> <offset>
		local p off; p=$(hexdec "${2:-}"); off=${3:-0}
		[[ "$off" =~ ^[0-9]+$ ]] || exit 1
		case "$p" in ""|/*|*..*) exit 1 ;; esac
		api_ready_paths | grep -qxF "$p" || exit 1
		tail -c +$((off + 1)) "$O/$p" ;;
	delivered) # delivered <id> <hex rel>
		local id=${2:-} rel; rel=$(hexdec "${3:-}")
		[[ "$id" =~ ^[A-Za-z0-9_-]{6,40}$ ]] && grep -qxF "$id	$rel" "$R/done.tsv" || die "not ready"
		grep -qxF "$id	$rel" "$R/delivered.tsv" || printf '%s\t%s\n' "$id" "$rel" >> "$R/delivered.tsv"
		local s; s=$(slug "$rel")
		rm -f "$O/$rel" "$O/${rel%.mp4}.en.vtt" "$O/_assets/thumbs/$s.jpg" "$O/_assets/previews/$s.mp4"
		log "delivered to car: $rel"
		echo '{"ok":true}' ;;
	*) die "unknown command" ;;
	esac
}
api_ready_paths() { SSH_ORIGINAL_COMMAND=ready api | cut -f4; }

# ---------------------------------------------------------------- scheduler
# when the regular batch should start: the next REG_HOUR after the oldest waiting request,
# pulled earlier if the batch would not finish within 24 h of that request
next_regular() {
	local oldest secs start dl
	read -r oldest secs < <(items_json | jq -r '[.[] | select(.prio == "regular") | select(any(.files[]; .st == "queued" or .st == "converting"))]
		| if length == 0 then "0 0" else "\(map(.ts) | min) \(map(.files[] | select(.st == "queued") | .dur) | add // 0)" end')
	[ "$oldest" = 0 ] && { echo 0; return; }
	start=$(date -d "$(date -d "@$oldest" +%F) $REG_HOUR:00" +%s); [ "$start" -lt "$oldest" ] && start=$((start + 86400))
	dl=$(( oldest + 86400 - 3600 - secs / (SPEED * GPUS) ))
	[ "$dl" -lt "$start" ] && start=$dl
	echo "$start"
}

sched() {
	exec 8>"$R/sched.lock"; flock -n 8 || return 0
	local items urgent regular go_reg work inflight_n
	items=$(items_json)
	# forget requests that reached the car more than 14 days ago
	for id in $(jq -r '.[] | select(all(.files[]; .st == "delivered")) | select(.ts < (now - 14*86400)) | .id' <<<"$items"); do
		mv -f "$R/items/$id.json" "$R/cancelled/$id.json"
	done
	urgent=$(jq -r '[.[] | select(.prio == "urgent") | .files[] | select(.st == "queued")] | length' <<<"$items")
	regular=$(jq -r '[.[] | select(.prio == "regular") | .files[] | select(.st == "queued")] | length' <<<"$items")
	go_reg=0
	if [ "$regular" -gt 0 ]; then
		if [ -f "$R/handoff" ] || [ "$(date +%s)" -ge "$(next_regular)" ]; then go_reg=1; fi
	fi
	# work list: urgent first, then regular (if its time has come), each in request order
	jq -r --argjson reg "$go_reg" '[.[] | select(.prio == "urgent")] + (if $reg == 1 then [.[] | select(.prio == "regular")] else [] end)
		| .[] | .id as $id | .files[] | select(.st == "queued") | "\($id)|\(.src)|\(.rel)|\(.dur)"' <<<"$items" > "$R/work.tmp"
	( flock 9; mv -f "$R/work.tmp" "$R/work.txt" ) 9>"$R/work.lock"
	work=$(wc -l < "$R/work.txt"); inflight_n=$(ls "$R"/inflight_w* 2>/dev/null | wc -l)

	if [ "$work" -gt 0 ] || [ "$inflight_n" -gt 0 ]; then
		ffmpeg_running tesla_ffmpeg && { log "waiting: the big batch job (tesla_ffmpeg) has the GPUs"; return 0; }
		if [ ! -f "$R/handoff" ]; then
			miner_mode > "$R/handoff"
			if [ "$(cat "$R/handoff")" = on ]; then bash "$MINE" off >/dev/null 2>&1; log "miner OFF: GPUs handed to transcoding ($urgent urgent, $([ $go_reg = 1 ] && echo $regular || echo 0) regular files)"
			else log "GPUs idle (miner was off): transcoding"; fi
		fi
		if ! ffmpeg_running tesla_req; then
			cp -f "$D/tworker.sh" "$D/common.sh" "$R/" 2>/dev/null
			docker rm -f tesla_req >/dev/null 2>&1
			docker run -d --rm --name tesla_req --runtime=nvidia -e NVIDIA_VISIBLE_DEVICES=all -e NVIDIA_DRIVER_CAPABILITIES=all \
				-v /etc/localtime:/etc/localtime:ro -v "$MEDIA":/data:ro -v "$O":/out --entrypoint bash lscr.io/linuxserver/ffmpeg:latest \
				-c "$(for g in $(seq 0 $(( ${GPUS:-2} - 1 ))); do printf 'bash /out/_req/tworker.sh %s %s & sleep 2; ' $g $((g+1)); done) wait" >/dev/null && log "transcoder started"
		fi
	elif [ -f "$R/handoff" ] && ! ffmpeg_running tesla_req; then
		if [ "$(cat "$R/handoff")" = on ]; then bash "$MINE" on >/dev/null 2>&1; log "queue empty: miner back ON"; fi
		rm -f "$R/handoff"
	fi
}

status_text() {
	echo "miner: $(miner_mode)   transcoding: $([ -f "$R/handoff" ] && echo yes || echo no)   next regular batch: $(n=$(next_regular); [ "$n" = 0 ] && echo none || date -d "@$n" '+%a %H:%M')"
	items_json | jq -r '.[] | "\(.prio)\t\(.label)\t" + ([.files[].st] | group_by(.) | map("\(.[0]) \(length)") | join(", "))'
	tail -n 5 "$R/req.log" 2>/dev/null
}

case "${1:-status}" in
	api) api ;;
	sched) sched ;;
	status) status_text ;;
	*) echo "usage: req.sh api|sched|status"; exit 1 ;;
esac

#!/usr/bin/env bash
# Run from the repo root on the same Docker engine as the original images.
set -euo pipefail
mode=${1:---build}
case "$mode" in
    --existing|--build) ;;
    *) echo "Usage: $0 [--existing|--build]" >&2; exit 2 ;;
esac
baseline=98dbe9f
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
if [[ $mode == --build ]]; then
    git archive "$baseline" services | tar -x -C "$work"
else
    echo "Reading existing baseline and local tags without rebuilding. Source revisions are not checked." >&2
fi

measure() {
    if [[ $mode == --build ]] && ! docker build --progress=plain -t "$1" "$2" >"$work/build.log" 2>&1; then
        tail -n 60 "$work/build.log" >&2
        return 1
    fi
    docker history --human=false --format '{{.Size}}' "$1" |
        awk -v tag="$1" '{sub(/B$/, ""); if ($0 !~ /^[0-9]+$/) bad=1; total+=$0}
            END {if (bad || !total) print tag " layer total unavailable"
                 else printf "%s layers: %.2f MiB\n", tag, total/1048576}' >&2
    docker image inspect "$1" --format '{{.Size}}'
}

printf '| Service | Before (MiB) | After (MiB) | Limit (MiB) |\n'
printf '|---|---:|---:|---:|\n'
result=0
for service in api worker frontend; do
    case "$service" in
        api) limit=240 ;;
        worker) limit=230 ;;
        frontend) limit=50 ;;
    esac
    before=$(measure "beacon-$service:baseline" "$work/services/$service")
    after=$(measure "beacon-$service:local" "services/$service")
    awk -v name="$service" -v b="$before" -v a="$after" -v cap="$limit" \
        'BEGIN {printf "| %s | %.2f | %.2f | %d |\n", name, b/1048576, a/1048576, cap}'
    if (( after > limit * 1048576 )); then
        echo "$service exceeds its limit" >&2
        result=1
    fi
done
exit "$result"

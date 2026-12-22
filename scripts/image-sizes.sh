#!/usr/bin/env bash
# Run from the repo root on the same Docker engine as the original images.
set -euo pipefail
baseline=98dbe9f
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git archive "$baseline" services | tar -x -C "$work"

measure() {
    docker build -q -t "$1" "$2" >&2
    docker image inspect "$1" --format '{{.Size}}'
}

printf '| Service | Before (MiB) | After (MiB) | Limit (MiB) |\n'
printf '|---|---:|---:|---:|\n'
result=0
for service in api worker frontend; do
    case "$service" in
        api) limit=220 ;;
        worker) limit=200 ;;
        frontend) limit=100 ;;
    esac
    before=$(measure "beacon-$service:baseline" "$work/services/$service")
    after=$(measure "beacon-$service:local" "services/$service")
    printf '| %s | %s | %s | %s |\n' "$service" "$((before/1048576))" "$((after/1048576))" "$limit"
    if (( after > limit * 1048576 )); then
        echo "$service exceeds its limit" >&2
        result=1
    fi
done
exit "$result"

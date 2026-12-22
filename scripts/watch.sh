#!/usr/bin/env bash
# Run from a second machine while Jenkins switches slots. Ctrl+C after the SHA changes.
set -eu
url=${1:?Pass the public HTTPS URL}
while true; do
    printf '%s ' "$(date -u +%FT%TZ)"
    if response=$(curl -fsS --max-time 3 "$url/version"); then
        echo "$response" | jq -er '.commit' || echo INVALID
    else
        echo FAILED
    fi
    sleep 0.5
done

#!/usr/bin/env bash
# Run on the demo database. This creates one order.
set -euo pipefail
url=${1:-http://127.0.0.1:8090}
sha=${2:-$(git rev-parse --short=7 HEAD)}
get() {
    curl -fsS --max-time 5 "$url/$1"
}
get '' >/dev/null
get health | jq -e '.status == "ok"'
get version | jq -e --arg sha "$sha" '.commit == $sha'
id=$(curl -fsS --max-time 5 -H 'Content-Type: application/json' \
    -d '{"customer":"Demo","item":"Dosa"}' "$url/api/orders" | jq -er '.id')
for attempt in {1..15}; do
    status=$(get "api/orders/$id" | jq -er '.status')
    echo "Order $id is $status"
    if [ "$status" = preparing ]; then
        exit 0
    fi
    sleep 1
done
echo "Worker did not update the order in time" >&2
exit 1

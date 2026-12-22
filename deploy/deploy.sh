#!/usr/bin/env bash
# Jenkins passes the same Git tag it used to build and push all three images.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
export IMAGE_TAG=${1:-}
if [[ ! "$IMAGE_TAG" =~ ^[a-f0-9]{7,40}$ ]]; then
    echo 'Expected a Git commit SHA' >&2
    exit 1
fi
exec 9>.deploy.lock
flock -n 9 || { echo 'Another deployment is running'; exit 1; }

live=none
if [ -f active_slot ]; then
    live=$(cat active_slot)
fi
case "$live" in
    blue) target=green; api=3002; frontend=8082 ;;
    green|none) target=blue; api=3001; frontend=8081 ;;
    *) echo 'Invalid active_slot'; exit 1 ;;
esac

candidate() {
    docker compose -f "compose.$target.yaml" "$@"
}
previous() {
    docker compose -f "compose.$live.yaml" "$@"
}
switch_to() {
    sudo -n /usr/local/sbin/beacon-switch "$1"
}
check_api() {
    local base=$1
    curl -fsS --max-time 5 "$base/health" | jq -e '.status == "ok"' >/dev/null || return 1
    curl -fsS --max-time 5 "$base/version" | jq -e --arg tag "$IMAGE_TAG" '.commit == $tag' || return 1
    curl -fsS --max-time 5 "$base/api/orders" | jq -e 'type == "array"' >/dev/null
}

switched=no
worker_stopped=no
rollback() {
    trap - EXIT
    echo "Deployment failed. Collecting $target diagnostics."
    candidate ps -a || true
    # Keep application logs off the Jenkins console. They may contain private data.
    candidate logs --tail 60 >"failed-$target-$IMAGE_TAG.log" 2>&1 || true
    if [ "$live" != none ]; then
        if [ "$switched" = yes ]; then
            switch_to "$live" || { echo 'Restore failed. Leaving both slots available.'; exit 1; }
        fi
        candidate stop worker || true
        if [ "$worker_stopped" = yes ]; then
            previous start worker || { echo 'Check the previous worker'; exit 1; }
        fi
    fi
    candidate down || true
    echo "Candidate rejected. Previous slot: $live"
    exit 1
}

echo "Deploying $IMAGE_TAG to $target. Current slot: $live"
# A registry failure must leave the entire existing stack alone.
candidate pull
trap rollback EXIT
candidate up -d --wait --wait-timeout 90 api frontend
check_api "http://127.0.0.1:$api"
curl -fsS --max-time 5 "http://127.0.0.1:$frontend/" >/dev/null

# Only one worker should consume the shared queue at a time.
if [ "$live" != none ]; then
    worker_stopped=yes
    previous stop worker
fi
candidate up -d --wait --wait-timeout 60 worker
switched=yes
switch_to "$target"

# Check the actual upstream after the reload. Old Nginx processes may still drain.
for attempt in {1..10}; do
    if check_api http://127.0.0.1:8091 && curl -fsS --max-time 5 http://127.0.0.1:8091/ >/dev/null; then
        echo "$target" >active_slot.new
        mv active_slot.new active_slot
        trap - EXIT
        echo "Live: $target $IMAGE_TAG"
        if [ "$live" != none ]; then
            sleep 5
            previous down || echo "Warning: manually inspect old $live containers"
        fi
        exit 0
    fi
    sleep 1
done
echo 'Gateway smoke test failed'
exit 1

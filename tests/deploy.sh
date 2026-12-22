#!/usr/bin/env bash
# No real containers, sudo, network or Nginx. Exercise the actual deployment script.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp deploy/deploy.sh "$work"
cd "$work"
export PATH="$work:$PATH"
cat >docker <<'MOCK'
#!/bin/bash
echo "$*" >> actions
case "$SCENARIO:$*" in
    registry:*pull) exit 1 ;;
    worker:*up*worker) exit 1 ;;
esac
MOCK
cat >sudo <<'MOCK'
#!/bin/bash
echo "switch ${!#}" >> actions
MOCK
cat >curl <<'MOCK'
#!/bin/bash
url=${!#}
case "$SCENARIO:$url" in
    timeout:*3002/health) exit 28 ;;
    gateway:*8091/version) echo '{"commit":"badcafe"}'; exit 0 ;;
    mismatch:*3002/version) echo '{"commit":"abcdef12"}'; exit 0 ;;
esac
case "$url" in
    */health) echo '{"status":"ok"}' ;;
    */version) echo '{"commit":"abcdef1"}' ;;
    */api/orders) echo '[]' ;;
    *) echo 'Beacon' ;;
esac
MOCK
printf '#!/bin/bash\nexit 0\n' >sleep
chmod +x docker sudo curl sleep

for SCENARIO in registry timeout mismatch worker gateway success first; do
    export SCENARIO
    echo blue >active_slot
    if [ "$SCENARIO" = first ]; then rm active_slot; fi
    : >actions
    if bash deploy.sh abcdef1 >test.log 2>&1; then
        case "$SCENARIO" in
            success) grep -qx green active_slot; grep -q 'blue.yaml down' actions ;;
            first) grep -qx blue active_slot ;;
            *) cat test.log; exit 1 ;;
        esac
    else
        grep -qx blue active_slot
        if grep -q 'blue.yaml down' actions; then exit 1; fi
        case "$SCENARIO" in
            registry) [ "$(wc -l <actions)" -eq 1 ] ;;
            timeout|mismatch) grep -q 'green.yaml down' actions; if grep -q switch actions; then exit 1; fi ;;
            worker) grep -q 'blue.yaml start worker' actions ;;
            gateway) grep -q 'switch green' actions; grep -q 'switch blue' actions; grep -q 'blue.yaml start worker' actions ;;
            *) cat test.log; exit 1 ;;
        esac
    fi
    echo "Passed: $SCENARIO"
done

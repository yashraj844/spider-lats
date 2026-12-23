#!/usr/bin/env bash
# Run from the laptop after build 24, with no deployment or real orders in flight.
set -euo pipefail
cd "$(dirname "$0")/.."
url=https://orbit-beacon-yash844.eastasia.cloudapp.azure.com
remote() {
    ssh -T -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
        -o ConnectTimeout=8 -i "$HOME/Downloads/orbit-beacon_key.pem" azureuser@20.24.64.216 "$@"
}
get(){ curl -fsS --max-time 8 "$url/$1"; }
healthy(){
    get health | jq -e '.status=="ok"' >/dev/null &&
    get version | jq -e '.commit=="039c65e"' >/dev/null
}
out=$(mktemp -d "$HOME/beacon-proof.XXXXXX")
echo "Evidence directory: $out"
exec > >(tee "$out/checks.txt") 2>&1
date -u
healthy
echo 'Public health OK, release 039c65e'
# Only retain known console markers. Never print arbitrary log lines.
if docker exec jenkins cat /var/jenkins_home/jobs/beacon-pipeline/builds/24/log |
    grep -aoE 'Started by GitHub push|\[Pipeline\] \{ \((Lint|Test|Secret Scan|Deployment checks|Build Images|Image Scan|Push Images|Deploy)\)|Live: (green|blue) 039c65e|Finished: SUCCESS' > "$out/jenkins-24.txt"; then
    cat "$out/jenkins-24.txt"
else
    echo 'Jenkins markers unavailable. Check console manually.'
fi
remote 'bash -se' <<'REMOTE'
set -uo pipefail
read -r addr _ localaddr port <<< "$SSH_CONNECTION"
sudo -n /usr/sbin/sshd -T -C "user=azureuser,addr=$addr,host=$addr,laddr=$localaddr,lport=$port" |
grep -E '^(passwordauthentication|kbdinteractiveauthentication|pubkeyauthentication|authenticationmethods) '
systemctl is-enabled docker nginx
cd ~/orbit-beacon-prod
test "$(cat active_slot)" = green
docker inspect -f '{{.Name}} {{.Config.Image}} {{.HostConfig.RestartPolicy.Name}} {{.State.Health.Status}}' beacon-green-worker-1
REMOTE
read -rp 'No real orders or builds active? Type DRILL to create a demo order, crash the green worker and reboot Azure (brief outage): ' answer
[[ $answer == DRILL ]] || exit 0
id=$(curl -fsS --max-time 10 -H 'Content-Type: application/json' -d '{"customer":"Demo","item":"Dosa"}' "$url/api/orders" | jq -er '.id')
[[ $id =~ ^[0-9]+$ ]]
order(){ get "api/orders/$id" | jq -e '.status=="preparing"' >/dev/null; }
for i in {1..20}; do order && break; sleep 1; done
order
echo "Demo order $id preparing"
remote 'bash -se' <<'REMOTE'
set -uo pipefail
cd ~/orbit-beacon-prod
exec 9>.deploy.lock
flock -n 9
test "$(cat active_slot)" = green
w=beacon-green-worker-1
inspect(){ docker inspect -f "$1" "$w"; }
test "$(inspect '{{.Config.Image}}')" = imyash006/beacon-worker:039c65e
test "$(inspect '{{.HostConfig.RestartPolicy.Name}}')" = unless-stopped
test "$(inspect '{{.State.Health.Status}}')" = healthy
before=$(inspect '{{.RestartCount}}')
echo "Worker restart count before $before"
# Signal only this container's main process, without marking it manually stopped.
sudo -n python3 - "$w" <<'CRASH'
import os, signal, subprocess, sys
def pid():
    return int(subprocess.check_output(['docker','inspect','-f','{{.State.Pid}}',sys.argv[1]]))
target = pid()
if target <= 1:
    raise SystemExit('Worker stopped')
fd = os.pidfd_open(target)
if pid() != target:
    raise SystemExit('Worker changed')
signal.pidfd_send_signal(fd, signal.SIGKILL)
CRASH
for i in {1..90}; do
    after=$(inspect '{{.RestartCount}}')
    if ((after>before)) && [[ $(inspect '{{.State.Health.Status}}') == healthy ]]; then
        echo "Worker healthy after ${SECONDS}s, restart count $after"
        exit 0
    fi
    sleep 1
done
echo 'Worker restart not verified. Skipping reboot.'
exit 1
REMOTE
healthy && order || exit 1
old=$(remote cat /proc/sys/kernel/random/boot_id)
[[ -n $old ]]
echo "Requesting reboot at $(date -u)"
start=$SECONDS
remote 'sudo -n systemctl reboot' || echo 'SSH disconnected or reboot request failed. Checking boot ID.'
for i in {1..60}; do
    sleep 4
    if healthy && new=$(remote cat /proc/sys/kernel/random/boot_id) && [[ -n $new && $old != "$new" ]] && order &&
       remote 'docker inspect -f "{{.State.Health.Status}}" beacon-green-worker-1' | grep -qx healthy; then
        echo "Boot ID changed. HTTPS healthy, same SHA and demo order verified after $((SECONDS-start))s."
        remote 'docker ps --filter name=beacon- --format "{{.Names}} {{.Status}}"'
        exit 0
    fi
    ((SECONDS-start < 300)) || break
done
echo 'Reboot recovery unconfirmed. Inspect Azure before retrying.'
exit 1

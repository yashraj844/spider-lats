#!/usr/bin/env bash
# Run on the laptop. Only the Jenkins public key and the command guard go to Azure.
set -euo pipefail
cd "$(dirname "$0")/.."
ip=${1:?Usage: bash scripts/connect-jenkins.sh VM_IP VM_KEY}
admin=${2:?Missing VM key file}
key="$HOME/.ssh/jenkins-deploy-key"
[[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ && -r $admin && -r $key && -r $key.pub ]] || {
    echo 'Check the VM address, VM key and ~/.ssh/jenkins-deploy-key pair.' >&2
    exit 1
}
read -r type data _ < "$key.pub"
[[ $type == ssh-ed25519 && $data =~ ^[A-Za-z0-9+/]+=*$ ]] || exit 1
echo 'Local Jenkins deploy key (for reference only):'
ssh-keygen -lf "$key.pub"
hostkey=$(ssh-keygen -F "$ip" | awk '$2=="ssh-ed25519" {print $2, $3}' | sort -u)
[[ $hostkey == "ssh-ed25519 "* && $hostkey != *$'\n'* ]] || {
    echo 'Expected one ED25519 host key for the VM in known_hosts.' >&2
    exit 1
}
fingerprint=$(echo "$hostkey" | ssh-keygen -lf - | awk '{print $2}')
echo 'In Azure VM > Run command > RunShellScript, run:'
echo 'ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub'
read -rp 'Paste the Azure ED25519 output line or its fingerprint (SHA256: optional): ' input
# Accept the OpenSSH line or just the digest. Compare all 43 characters exactly.
pattern='^[[:space:]]*(256[[:space:]]+)?(SHA256:)?([A-Za-z0-9+/]{43})([[:space:]]+[^[:space:]]+[[:space:]]+\(ED25519\))?[[:space:]]*$'
if [[ ! $input =~ $pattern ]]; then
    echo 'Invalid format. Copy the full line from the Azure ssh-keygen command.' >&2
    exit 1
fi
expected="SHA256:${BASH_REMATCH[3]}"
[[ $expected == "$fingerprint" ]] || { echo 'Azure fingerprint differs from the saved VM host key. Stopped.' >&2; exit 1; }

umask 077
hosts=$(mktemp "$HOME/Downloads/beacon-known-hosts.XXXXXX")
printf '%s %s\n' "$ip" "$hostkey" > "$hosts"
opts=(-o IdentitiesOnly=yes -o ControlPath=none -o StrictHostKeyChecking=yes
    -o "UserKnownHostsFile=$hosts" -o HostKeyAlgorithms=ssh-ed25519 -o ConnectTimeout=15)
{
    printf '%s\n' "$type $data"
    cat deploy/jenkins-command
} | ssh "${opts[@]}" -i "$admin" "azureuser@$ip" 'set -eu
    test "$(hostname -s)" = orbit-beacon
    cd "$HOME/orbit-beacon-prod"
    test -f deploy.sh
    umask 077
    read -r pub
    auth="$HOME/.ssh/authorized_keys"
    test -s "$auth"
    entry="restrict,command=\"/bin/bash $HOME/orbit-beacon-prod/jenkins-command\" $pub beacon-jenkins"
    if grep -Fq "$pub" "$auth" && ! grep -Fxq "$entry" "$auth"; then
        echo "This key already has a different authorization. Stopping." >&2
        exit 1
    fi
    guard=$(mktemp ./jenkins-command.XXXXXX)
    cat > "$guard"
    test -s "$guard"
    bash -n "$guard"
    mv "$guard" jenkins-command
    if ! grep -Fxq "$entry" "$auth"; then
        printf "\n%s\n" "$entry" >> "$auth"
    fi'
ssh "${opts[@]}" -i "$key" "azureuser@$ip" beacon-check
echo "Jenkins vm-known-hosts file: $hosts"
echo "Jenkins azure-vm-host value: $ip"

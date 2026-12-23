#!/usr/bin/env bash
# Run from the laptop. Supply the DNS name to also prepare the application infrastructure.
set -euo pipefail
cd "$(dirname "$0")/.."
ip=${1:?Usage: bash scripts/setup-azure.sh VM_IP SSH_KEY [DNS_NAME|--resume|--https|--hide-version]}
key=${2:?Missing SSH key path}
domain=${3:-}
if [[ ! $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ || ! -f $key || ! -r $key || $# -gt 3 ]]; then
    echo 'Expected a VM IPv4 address and a readable SSH key file.' >&2
    exit 1
fi
remote() {
    local tty=()
    if [[ $1 == -t ]]; then tty=(-t); shift; fi
    ssh "${tty[@]}" -i "$key" -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o ControlPath=none \
        -o ConnectTimeout=15 -o ServerAliveInterval=20 "azureuser@$ip" "$@"
}
if [[ $domain == --hide-version || $domain == --https ]]; then
    remote 'bash -s' < deploy/hide-version.sh
    if [[ $domain == --hide-version ]]; then exit 0; fi
fi
if [[ $domain == --resume ]]; then
    echo 'Resuming VM setup using the installed configuration and database credentials.'
    remote 'bash -s' < deploy/finish-vm.sh
    exit 0
fi
# Certbot can create a second server block with the same name on an earlier run.
mode=$domain
if [[ $mode == --https ]]; then
    domain=$(remote 'set -e
        test "$(hostname -s)" = orbit-beacon
        sudo -n nginx -t
        sudo -n cat /etc/nginx/conf.d/beacon.conf' |
        awk '$1 == "server_name" {sub(/;$/, "", $2); print $2}' | sort -u)
    [[ -n $domain ]] || { echo 'Missing Beacon server name.' >&2; exit 1; }
fi
if [[ -n $domain ]]; then
    if [[ ! $domain =~ ^([a-z0-9][a-z0-9-]*\.)+[a-z]+$ ]] ||
       [[ $(getent ahostsv4 "$domain" | awk '{print $1}' | sort -u) != "$ip" ]]; then
        echo "DNS name must resolve to $ip. Check the Azure label or wait for DNS." >&2
        exit 1
    fi
fi
if [[ $mode == --https ]]; then
    echo "Checking public HTTP for $domain before requesting a certificate..."
    # The application upstream can return 502 until Jenkins deploys the first release.
    probe() {
        curl -q -sS --max-time 15 --output /dev/null --write-out "$1" "$2"
    }
    probe 'HTTP status %{http_code}\n' "http://$domain/"
    # Keep the terminal interactive for Certbot's email and agreement prompts.
    remote -t "set -e
        if ! sudo -n test -e /etc/nginx/beacon/pre-tls.conf.bak; then
            sudo -n cp -a /etc/nginx/conf.d/beacon.conf /etc/nginx/beacon/pre-tls.conf.bak
        fi
        sudo -n certbot --nginx --redirect --keep-until-expiring --cert-name '$domain' -d '$domain'
        sudo -n nginx -t
        sudo -n systemctl enable --now certbot.timer
        sudo -n certbot renew --cert-name '$domain' --dry-run"
    redirect=$(probe '%{http_code} %{redirect_url}' "http://$domain/")
    if [[ $redirect != "301 https://$domain/" && $redirect != "308 https://$domain/" ]]; then
        echo "Unexpected HTTP redirect: $redirect" >&2
        exit 1
    fi
    status=$(probe '%{http_code}' "https://$domain/health")
    echo "HTTPS certificate and redirect verified for $domain. /health returned $status."
    if [[ $status != 200 ]]; then
        echo 'App health pending. Before the first Jenkins release a 502 is expected.'
    fi
    exit 0
fi
echo 'Installing host packages on orbit-beacon...'
remote 'bash -s' < deploy/install-host.sh
# Open a fresh session so the new Docker group is effective.
remote 'set -e
    docker version --format "Docker Engine {{.Server.Version}}"
    docker compose version
    for service in docker nginx; do
        printf "%s: " "$service"
        systemctl is-active "$service"
    done
    certbot --version'
if [[ -z $domain ]]; then
    echo 'Host ready. Run again with the DNS name as the third argument to prepare Beacon.'
    exit 0
fi

echo "Preparing Beacon for $domain..."
# Transfer only the required deployment files, including local edits. Never send .env or the key.
tar -cf - .env.example deploy/{prepare-vm.sh,finish-vm.sh,deploy.sh,beacon-switch,beacon-sudoers,beacon.conf} \
    deploy/compose.{infra,blue,green}.yaml deploy/upstream-{blue,green}.conf \
    nginx/50x.html services/api/migrations/*.sql |
    remote "set -e; umask 077; src=\$(mktemp -d ~/beacon-source.XXXXXXXX); echo \"Source: \$src\"; tar -xf - -C \"\$src\"; cd \"\$src\"; bash deploy/prepare-vm.sh '$domain'"

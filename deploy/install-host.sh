#!/usr/bin/env bash
# Runs over SSH on the dedicated Azure VM, before prepare-vm.sh.
set -euo pipefail
. /etc/os-release
if [[ $(id -un) != azureuser || $(hostname -s) != orbit-beacon ||
      $ID != ubuntu || $VERSION_ID != 24.04 || $(uname -m) != x86_64 ]]; then
    echo 'Expected azureuser on orbit-beacon (Ubuntu 24.04 x86_64).' >&2
    exit 1
fi
if [[ -e ~/orbit-beacon-prod || -e /etc/nginx/conf.d/beacon-upstream.conf ]]; then
    echo 'Existing Beacon installation found. Stopping before package changes.' >&2
    exit 1
fi
sudo -n true
apt_install() {
    sudo -n env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 install -y "$@" </dev/null
}

sudo -n apt-get update </dev/null
apt_install ca-certificates curl
if ! command -v docker >/dev/null; then
    sudo -n install -m 0755 -d /etc/apt/keyrings
    curl -fsSL --retry 3 https://download.docker.com/linux/ubuntu/gpg |
        sudo -n tee /etc/apt/keyrings/docker.asc >/dev/null
    sudo -n chmod 0644 /etc/apt/keyrings/docker.asc
    sudo -n tee /etc/apt/sources.list.d/docker.sources >/dev/null <<'REPO'
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: noble
Components: stable
Architectures: amd64
Signed-By: /etc/apt/keyrings/docker.asc
REPO
    sudo -n apt-get update </dev/null
    apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
docker compose version
apt_install nginx jq openssl certbot python3-certbot-nginx
sudo -n systemctl enable --now docker nginx
sudo -n usermod -aG docker azureuser
sudo -n nginx -t

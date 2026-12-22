#!/usr/bin/env bash
# One-time setup for a NEW Ubuntu VM. Do not run this on the Jenkins laptop.
set -euo pipefail
cd "$(dirname "$0")/.."
domain=${1:?Usage: bash deploy/prepare-vm.sh app.example.org}
if [[ ! "$domain" =~ ^([a-z0-9][a-z0-9-]*\.)+[a-z]+$ ]]; then
    echo 'Supply a lowercase DNS hostname without a scheme or path'
    exit 1
fi
if [ "$(id -un)" != azureuser ]; then
    echo 'The Jenkinsfile and sudoers entry expect the deploy account azureuser'
    exit 1
fi
target="$HOME/orbit-beacon-prod"
if [ -e "$target" ] || [ -e /etc/nginx/conf.d/beacon-upstream.conf ]; then
    echo 'Existing deployment found. Stopping to preserve it.'
    exit 1
fi
docker info >/dev/null
docker compose version
for cmd in jq curl openssl nginx flock; do command -v "$cmd"; done
sudo -n visudo -cf deploy/beacon-sudoers
# Resolve image tags before creating persistent state. Pull never starts a database.
POSTGRES_PASSWORD=preflight docker compose --env-file .env.example -f deploy/compose.infra.yaml pull
mkdir -m 700 "$target"
cp deploy/compose.*.yaml deploy/deploy.sh "$target/"
# Postgres reads the bind mount as its own UID. Keep the parent and .env private.
install -d -m 755 "$target/migrations"
install -m 644 services/api/migrations/*.sql "$target/migrations/"
umask 077
password=$(openssl rand -hex 24)
sed "s/^POSTGRES_PASSWORD=$/POSTGRES_PASSWORD=$password/" .env.example >"$target/.env"
unset password

sudo install -d -m 755 /etc/nginx/beacon
sudo install -m 644 deploy/upstream-*.conf nginx/50x.html /etc/nginx/beacon/
sudo install -m 644 deploy/upstream-blue.conf /etc/nginx/conf.d/beacon-upstream.conf
sudo install -m 755 deploy/beacon-switch /usr/local/sbin/beacon-switch
sudo install -m 440 deploy/beacon-sudoers /etc/sudoers.d/beacon
sed "s/BEACON_DOMAIN/$domain/" deploy/beacon.conf | sudo tee /etc/nginx/conf.d/beacon.conf >/dev/null
bash deploy/finish-vm.sh

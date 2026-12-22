#!/usr/bin/env bash
# Finish first-time provisioning after the VM files and Nginx site have been installed.
set -euo pipefail
if [[ $(id -un) != azureuser || $(hostname -s) != orbit-beacon ]]; then
    echo 'Expected azureuser on orbit-beacon.' >&2
    exit 1
fi
cd "$HOME/orbit-beacon-prod"
if [[ -e active_slot || ! -s .env || ! -s compose.infra.yaml || ! -s migrations/001_init.sql ]]; then
    echo 'Expected an initialized Beacon directory with no active release.' >&2
    exit 1
fi
sudo -n test -s /etc/nginx/conf.d/beacon.conf
sudo -n test -s /etc/nginx/conf.d/beacon-upstream.conf
docker compose -f compose.infra.yaml config -q

# Ubuntu includes conf.d inside http. Leave the site and any Certbot edits intact.
bucket=/etc/nginx/conf.d/beacon-server-names.conf
if ! result=$(sudo -n nginx -t 2>&1); then
    if [[ $result != *'increase server_names_hash_bucket_size: 64'* || -e $bucket || -L $bucket ]]; then
        echo "$result" >&2
        exit 1
    fi
    echo 'Increasing the Nginx server name hash bucket from 64 to 128.'
    printf '%s\n' 'server_names_hash_bucket_size 128;' | sudo -n tee "$bucket" >/dev/null
    if ! sudo -n nginx -t; then
        sudo -n unlink "$bucket"
        exit 1
    fi
else
    echo "$result"
fi
sudo -n systemctl reload nginx

if ! docker network inspect beacon-backend >/dev/null 2>&1; then
    docker network create --internal beacon-backend
fi
if [[ $(docker network inspect -f '{{.Internal}}' beacon-backend) != true ]]; then
    echo 'Existing beacon-backend network is not internal. Stopping.' >&2
    exit 1
fi
docker compose -f compose.infra.yaml up -d --wait --wait-timeout 120 </dev/null
docker compose -f compose.infra.yaml exec -T postgres sh -c \
    'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT count(*) FROM orders;"' </dev/null
docker compose -f compose.infra.yaml exec -T redis redis-cli ping </dev/null | grep -Fx PONG
echo 'Database and Redis ready. Deploy the first SHA from Jenkins.'

#!/usr/bin/env bash
# Start only the local demo, never the separate Jenkins or blue/green projects.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -e .env ]; then
    umask 077
    sed "s/^POSTGRES_PASSWORD=$/POSTGRES_PASSWORD=$(openssl rand -hex 24)/" .env.example > .env
fi
export GIT_SHA=$(git rev-parse --short=7 HEAD)
export BUILD_TIME=$(date -u +%FT%TZ)
export GITHUB_USER=${GITHUB_USER:-yashraj844}
docker compose config --quiet
docker compose up --build --detach --wait --wait-timeout 180
docker compose ps

#!/usr/bin/env bash
# Dedicated Ubuntu VM only. Certbot can create a separate HTTP redirect server.
set -euo pipefail
[[ $(hostname -s) == orbit-beacon && $(id -un) == azureuser ]] || exit 1
file=/etc/nginx/conf.d/beacon-version.conf
sudo -n nginx -t
if sudo -n test -e "$file"; then
    sudo -n grep -Fxq 'server_tokens off;' "$file"
else
    # conf.d is included at http scope, so both servers inherit the setting.
    printf '%s\n' 'server_tokens off;' | sudo -n tee "$file" >/dev/null
    if ! sudo -n nginx -t; then
        sudo -n unlink "$file"
        exit 1
    fi
fi
sudo -n systemctl reload nginx

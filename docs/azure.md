# First deployment on a new Azure VM

This is the runbook for a fresh host. For the deployed release and measurements, see the [README](../README.md#azure-release-evidence). Do not provision over an existing deployment.

1. Confirm a student subscription with remaining credit and the spending limit enabled. Check compute, disk, network and public IP costs through the evaluation period. Stop if the offer would require personal spending. Pick an available Ubuntu 24.04 LTS x86-64 VM. Budget memory for both slots during the switch.
2. Use an SSH public key for the account `azureuser`. Allow inbound TCP 80 and 443 to the app, TCP 22 only from the Jenkins laptop's public IP. Review effective rules, including IPv6 if enabled. Keep 8080, 50000 and database ports closed. If the laptop's public IP changes, update the SSH rule. Keep key-only login and verify a second session works before closing the first.
3. Assign a [DNS name to the Azure public IP](https://learn.microsoft.com/en-us/azure/virtual-machines/create-fqdn). On first connection, compare the fingerprint shown by `ssh -o IdentitiesOnly=yes -i /path/to/key.pem azureuser@VM_IP` with the independent Azure result below before accepting it. Exit the session afterwards. Verify the VM's ED25519 fingerprint from Azure Run Command with `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. Compare it with the fingerprint for the IP in `ssh-keygen -F VM_IP -l` on the laptop. The setup uses the existing trusted entry for that IP and refuses unknown or changed keys.
4. From the repository root **on the laptop**, run `bash scripts/setup-azure.sh VM_IP /path/to/key.pem YOUR_HOST`. Replace VM_IP with the IPv4 address and YOUR_HOST with the full DNS name. Omit the hostname to only install and verify packages, then repeat with the hostname when DNS resolves. The host installer requires the dedicated Ubuntu 24.04 x86-64 VM named `orbit-beacon` and passwordless sudo. It uses [Docker's apt repository](https://docs.docker.com/engine/install/ubuntu/), installs Nginx and Certbot, adds azureuser to the root-equivalent Docker group and reconnects to test Docker access.
5. With a DNS name, the command also copies just the deployment files and SQL into a private directory and runs `deploy/prepare-vm.sh`. It generates a VM-only password, configures Nginx and its switch helper, starts Postgres and Redis on an internal network and checks the orders table and Redis. It refuses to overwrite an existing deployment. If the site was written but Nginx reported `increase server_names_hash_bucket_size: 64`, run `bash scripts/setup-azure.sh VM_IP /path/to/key.pem --resume` on the laptop. It tests a 128-byte bucket in a separate Nginx file, reloads only after validation, and completes the database checks using the existing credentials. It stops if a release is already active. Never delete the database to retry.
6. On the laptop run `bash scripts/setup-azure.sh VM_IP /path/to/key.pem --https`. The script reads the VM's Nginx hostname, checks DNS and public HTTP, backs up the site and runs Certbot interactively. Review the certificate terms in the terminal. It enables the renewal timer, tests renewal and checks the public redirect and certificate. A 502 on /health is expected before the first app release. After deployment require a 200 and run the full smoke test.
7. Follow [the Jenkins checklist](jenkins.md). The deploy stage expects images readable from the VM. Use a read-only registry token on the VM if Docker Hub images are private. Never commit credentials. Application releases use an existing remote deploy.sh. To change the deploy script, review and install it on the host before triggering the next release. New migrations on an existing volume need a separate plan.
8. Confirm a push starts the original job. Check HTTP redirects, HTTPS certificate validity, /health, /version and a real order with `bash scripts/smoke.sh https://YOUR_HOST EXPECTED_SHA`. Run `bash scripts/watch.sh https://YOUR_HOST | tee /tmp/beacon-switch.log` during the next release. Count failures and record both SHAs. There is a half-second pause after each request, so report observed failures rather than promising uninterrupted service between samples.

The laptop can disconnect after the release. Leave the VM and DNS available until evaluation and track remaining credit. Neither Jenkins nor the webhook relay belongs on this public VM.

## Existing VM with a version in the HTTP redirect

Certbot may give port 80 its own server block. Use the admin key from the laptop, with the host key already verified. This tests Nginx before a graceful reload. It does not rerun provisioning or issue certificates.

```bash
bash scripts/setup-azure.sh VM_IP /path/to/key.pem --hide-version
curl -sSI http://YOUR_HOST/
curl -sSI https://YOUR_HOST/
```

Expect a redirect to HTTPS and a 200 on HTTPS. Check both responses for `Server: nginx` without a version. The normal `--https` setup also installs this setting.

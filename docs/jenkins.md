# Reuse the existing Jenkins job

The existing laptop setup uses Docker, a container named `jenkins`, job `beacon-pipeline` and the external volume `jenkins_home`. Use the Docker context on which the original container exists.

1. Check `docker context show`, `docker ps -a --filter name=jenkins` and `docker inspect jenkins --format '{{json .Mounts}}'`. If stopped, start the same container with `docker start jenkins`. If missing, check the other Docker context. Do not create a second controller.
2. Open the existing job. Mark important runs **Keep this build forever** before new pushes, including the failed deployment if still retained. Back up the existing home volume privately with a consistent snapshot. Never commit or share that backup. The new Jenkinsfile raises retention to 100 runs once loaded. It cannot recover already discarded builds.
3. Check Pipeline, Git, GitHub, Credentials Binding and SSH Agent plugins in the existing instance. Use Pipeline script from SCM on main, script path Jenkinsfile. Verify the job is configured for the GitHub hook trigger before the first push. The Jenkinsfile declares the same trigger.
4. On the laptop run `bash scripts/connect-jenkins.sh VM_IP /path/to/azure-key.pem` with the static IPv4 address. Verify the server fingerprint through Azure Run Command as prompted. This authorizes the public key in `~/.ssh/jenkins-deploy-key.pub` for `beacon-check` and `beacon-deploy SHA` only. The forced command runs as `azureuser`. It checks Redis and Postgres without deploying. Confirm that the corresponding private key is the one already stored as `vm-ssh-key`. Keep the VM admin key out of Jenkins. To revoke this grant, remove only the matching beacon-jenkins line from azureuser's authorized_keys using the admin session.
5. Keep `dockerhub-creds` and the old `vm-host` unchanged. Add `azure-vm-host` (secret text containing just the VM IPv4 address) and `vm-known-hosts` (secret file printed by the script). This file is specific to the IP, even when the website has a DNS name. The Jenkinsfile with these IDs and `beacon-deploy` must be in the branch built by the job before triggering the release.
6. Only allow trusted code on this job. The controller has access to the Docker socket. Keep the dashboard and agent ports private. No build needs incoming traffic to port 50000 from the Internet.

## L2.1 Cloudflare Tunnel

Reuse the existing tunnel and GitHub webhook if still available. For a local relay, install jenkins/webhook.conf as a separate Nginx site on the laptop, test the config and reload. The relay listens only on 127.0.0.1:8092 and forwards POST /github-webhook/ to Jenkins on port 8080. Other paths return 404. Route the existing Cloudflare hostname to this relay.

If the previous URL was a Quick Tunnel and expired, run `cloudflared tunnel --url http://127.0.0.1:8092` on the laptop. Use the new HTTPS URL plus `/github-webhook/` in the existing GitHub webhook. Select push events, JSON and SSL verification. Match the webhook secret with the Jenkins GitHub plugin configuration. A temporary hostname can change when the tunnel restarts.

Verify a real push in GitHub's Recent Deliveries and the Jenkins build cause. Check the checked-out SHA against /version. A ping or manual build alone does not prove push-to-deploy. Leave the laptop and tunnel online when testing pushes. The Azure site can continue serving while the laptop is offline.

## Rebuilding on a separate clean machine only

The controller image and Compose definition are in jenkins/. Create the external jenkins_home volume once. Run `DOCKER_GID=$(stat -c '%g' /var/run/docker.sock) docker compose -f jenkins/docker-compose.yml up -d --build` on a Linux Docker host. Follow the setup wizard, install the plugins and configure the job and credentials above. Never run this bootstrap on the existing controller to test a job change.

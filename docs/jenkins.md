# Jenkins and the GitHub webhook

Jenkins runs in Docker on the build laptop. It builds and pushes images. Azure runs the app independently. If the laptop sleeps, the site stays online but new webhooks cannot reach Jenkins.

## 1. Start one controller

**Existing installation.** Check `docker context show` and `docker ps -a --filter name=jenkins`. If the controller is stopped, use `docker start jenkins`. Keep its home volume and mark important runs **Keep this build forever**. Do not bootstrap a second controller. Older containers may publish ports on every interface. Check `docker port jenkins` and keep the dashboard and agent port off public networks.

**Clean Linux host.** Use Docker Engine with a local Unix socket and Compose v2 or later. From the repository root, run the following on a fresh host only.

```bash
docker volume create jenkins_home
export DOCKER_GID=$(stat -c '%g' /var/run/docker.sock)
docker compose -f jenkins/docker-compose.yml up -d --build
docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

Use the one-time password privately at http://127.0.0.1:8080 and finish the wizard. Install Pipeline, Git, GitHub, Credentials Binding and SSH Agent. Keep anonymous access disabled. The Compose file binds the dashboard to loopback. This controller uses its host's Docker socket, so only trusted maintainers should control its Jenkinsfile and builds.

## 2. Connect the deployment key

Complete [Azure setup](azure.md) through HTTPS. Use two separate SSH keys. Keep the Azure admin key on the laptop. Jenkins gets a dedicated key that can only check dependencies or request deployment of a commit.

On a new laptop, create a deploy key once. Never overwrite an existing key.

```bash
mkdir -p ~/.ssh ~/Downloads
ssh-keygen -t ed25519 -f ~/.ssh/jenkins-deploy-key
bash scripts/connect-jenkins.sh VM_IP /path/to/azure-key.pem
```

The script expects the verified Azure ED25519 host key in known_hosts. Compare the fingerprint from Azure Run Command when prompted. The script adds the restricted public key to azureuser and tests `beacon-check`. It prints a known-hosts file path. To revoke the grant, remove just the matching beacon-jenkins entry using the admin account.

In **Manage Jenkins → Credentials**, create the following entries for the trusted pipeline. Keep their values out of Git.

| ID | Type | Value |
|---|---|---|
| `dockerhub-creds` | Username with password | Docker Hub username and a token with push access |
| `vm-ssh-key` | SSH username with private key | azureuser, the dedicated deploy key and its passphrase if set |
| `azure-vm-host` | Secret text | Static VM IPv4 address |
| `vm-known-hosts` | Secret file | File printed by connect-jenkins.sh |

For a fork, first replace the Docker Hub namespace in Jenkinsfile and both slot Compose files, and set the GitHub author in Jenkinsfile and scripts/local.sh. Do this before provisioning the VM. The VM pulls from those three repositories, so provide read access.

## 3. Configure the job

Create a Pipeline job named `beacon-pipeline`. Choose **Pipeline script from SCM → Git**, enter your repository HTTPS URL, set branch `*/main` and script path `Jenkinsfile`. Enable **GitHub hook trigger for GITScm polling** and save. The Jenkinsfile also declares this trigger.

## 4. Expose just the webhook (L2.1)

The tested route is GitHub → Cloudflare → Nginx on 8092 → Jenkins on 8080. The loopback addresses in the proxy configuration work because the containers share Jenkins's network namespace. On a fresh controller, create the proxy once from the repository root.

```bash
docker run -d --name webhook-proxy --network container:jenkins \
  -v "$PWD/jenkins/webhook.conf:/etc/nginx/conf.d/default.conf:ro" nginx:1.30.8-alpine
```

If this container already exists and is stopped, run `docker start webhook-proxy`. Check the route before starting the tunnel.

```bash
docker exec webhook-proxy nginx -t
docker exec webhook-proxy wget -q --spider http://127.0.0.1:8080/login
docker run --rm --network container:webhook-proxy \
  cloudflare/cloudflared:latest tunnel --url http://127.0.0.1:8092
```

Use the printed HTTPS URL followed by `/github-webhook/` in GitHub → Settings → Webhooks. Choose JSON, push events, SSL verification and Active. Match the webhook secret to the GitHub plugin configuration. The relay permits POST on that path and returns 404 for other paths. Never point the public tunnel at port 8080.

Keep the terminal open. A Quick Tunnel can change hostname after restart. Update the URL, check **Recent Deliveries** for a 2xx push, then verify the Jenkins build cause and the public commit. A successful ping tests delivery only. If a push was missed, inspect the delivery and Jenkins polling log before retrying. A manual build can recover a release but cannot demonstrate automatic triggering.

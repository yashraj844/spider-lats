# Beacon | Spider DevOps

[Open Beacon](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/) · [Health](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/health) · [Release](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/version)

Use demo data only. Everyone who visits can see orders.

Beacon is a small order board. The API saves each order in Postgres and queues its ID in Redis. The worker picks it up, estimates the delivery time and updates the order to `preparing`. Refreshing the page reads that updated row.

## Run the six services locally (L1.1–L1.4, L1.7, L1.8)

On Linux, install Git, Docker with Compose v2 or later, OpenSSL, curl and jq. For a fresh checkout, start with the first two commands. If you are already in the repository, start with the third.

```bash
git clone https://github.com/yashraj844/spider-lats.git
cd spider-lats
bash scripts/local.sh
bash scripts/smoke.sh
```

Open http://127.0.0.1:8090. `local.sh` creates a private `.env` if missing, builds the images with Git metadata and waits for all services. `smoke.sh` creates a demo order and waits for the worker. If HTTP_PORT changes, pass the URL to smoke.sh. Use an ordinary clone with Git history. The scripts read the commit from HEAD.

Only Nginx publishes a local port. Postgres runs the numbered SQL files once on a fresh volume. Existing volumes keep their data and passwords. Use `docker compose down` to stop the stack. Avoid the volume removal flag. The Jenkins job and host deployment are separate from this Compose project.

A successful smoke test ends with an order in `preparing`. That single result exercises Nginx, the API, both data stores and the worker. For a cloud rebuild, follow [Azure](docs/azure.md) first, then [Jenkins](docs/jenkins.md).

## What I checked (L0.1–L0.3)

The brief mentions NOTES.md. I could not find it in the starter checkout. The findings below come from the code, configuration and tests.

| Risk | Impact | How I found it | Change |
|---|---|---|---|
| Worker sent the text process.env.DB_PASSWORD | High | Checked the worker Pool against Compose | Read all DB fields from the environment |
| Worker kept 256 KiB per order in memory | High | Read the history array and compared it with the 128 MiB limit | Keep the order ID in logs, drop the array |
| A live worker process could be stuck | High | The old check used pgrep | Check a heartbeat after a database query and a completed Redis poll |
| API logged credentials and returned stack traces | High | Read startup and error handlers | Removed config dumps, old commented credentials and public exception details. Rotate any real values exposed previously |
| User input was part of SQL and HTML | High | Traced status, customer and item fields | Bind the status parameter and render order text with textContent |
| Redis startup could block HTTP | High | API waited for Redis before listening | Listen first and return 503 until dependencies respond within two seconds |
| Random test failure | Medium | Reproduced 17 minutes for 2 km. Test allowed only 16 | Check both ends of the traffic range with fixed random values |
| Fresh database could pass health checks without tables | High | Compose had no SQL initialization | Mount SQL on first boot and check real orders separately |
| Old JS after a release | Medium | Static filenames never changed despite immutable caching | Revalidate static assets |

## Image sizes (L1.5)

I set budgets for the three images built by Jenkins. The baseline is `98dbe9f`, which already used multi-stage builds. These are rounded Docker Desktop disk usage readings from the same laptop, converted from decimal MB to MiB (1 MiB = 1,048,576 bytes).

| Image | Before (MB) | After (MB) | After (approx. MiB) | Limit (MiB) | Reduction |
|---|---:|---:|---:|---:|---:|
| API | 286 | 238 | 227.0 | 240 | 17% |
| Worker | 275 | 232 | 221.3 | 230 | 16% |
| Frontend | 122 | 40.2 | 38.3 | 50 | 67% |

The first budgets (220, 200 and 100 MiB) underestimated the Node runtime cost and left the static site too much room. The worker's Node executable alone accounted for 146 MB. I kept the pinned runtime and allowed roughly 9–13 MiB per image for updates. All three original images exceed the revised budgets.

The API and worker install production dependencies in a build stage and copy Node into Alpine with libstdc++, libatomic and CA certificates. This keeps npm and other build tools out of the final layers. The frontend only serves static files, so Nginx Alpine Slim replaces the larger Nginx image.

Run `bash scripts/image-sizes.sh` from the repo root to build both revisions and compare Docker inspect Size in bytes against the limits. Use `bash scripts/image-sizes.sh --existing` to reuse the baseline and local tags if already built. The latter trusts the tags. Layer sums are diagnostics. The table uses rounded CLI readings and the script checks exact bytes.

## Request path and deployment

```mermaid
flowchart TD
    Push[GitHub push] --> Tunnel[Cloudflare Tunnel]
    Tunnel --> Relay[Webhook proxy]
    Relay --> Jenkins[Jenkins on laptop]
    Jenkins --> Hub[Docker Hub]
    Jenkins -->|SSH with SHA| Script[VM deploy.sh]
    Script -->|Pull by tag| Hub
    Script -->|Select upstream| Proxy[Host Nginx]
    Browser -->|HTTPS| Proxy
    Proxy -->|/| Frontend[Active frontend]
    Proxy -->|/api /health /version| API[Active API]
    API --> PG[(Postgres)]
    API --> Queue[(Redis)]
    Queue --> Worker
    Worker --> PG
```

The diagram shows the Azure deployment. The local developer stack uses one Compose project. The deployment uses host Nginx and three projects: shared infrastructure, blue and green.

### Follow a request (L1.6)

1. Nginx redirects HTTP to HTTPS. It serves the frontend through the active slot and sends `/api/orders` to that slot's API. The browser never needs a database address.
2. The API writes the order to Postgres and queues a message in Redis. The worker updates the same row. The page polls every five seconds.
3. Nginx compresses responses, sets security headers and limits API traffic per IP. The static files keep the same names across releases, so browsers revalidate them. If Nginx cannot reach the upstream, it can serve the custom 50x page.

### Follow a release (L2.8, L3.3)

Blue and green are two copies of the application on different loopback ports. Only one receives public traffic. [deploy.sh](deploy/deploy.sh) reads `active_slot`, pulls the other slot's images and checks the new API and frontend. It pauses the old worker before starting the new one because both share the queue.

Nginx then switches upstreams. The script checks health, the expected commit, orders and the home page through the VM's local gateway. It records the new slot only after those checks pass. If they fail after switching, it restores the previous upstream and worker. Changes to database rows are outside this rollback.

## Jenkins (L2.1–L2.10)

A GitHub push starts the pipeline through a webhook (L2.1). See [Jenkins setup and Cloudflare webhook](docs/jenkins.md) and [new VM setup](docs/azure.md). I chose a declarative pipeline because the order and failure conditions are visible in one file.

| Stage | Purpose |
|---|---|
| Lint and Test (L2.2) | Run Node syntax checks and the three test suites. The lint scripts check syntax only |
| Secret Scan (L2.3) | Gitleaks reads Git history with redaction enabled |
| Deployment checks | Validate shell syntax and run mocked release scenarios where jq is installed |
| Build Images (L2.4) | Use one short SHA and inject the API build time and GitHub username |
| Image Scan (L2.5) | Trivy exits with an error on HIGH or CRITICAL findings |
| Push Images (L2.6) | Authenticate with the Jenkins credential and push to Docker Hub |
| Deploy (L2.7–L2.8) | Verify the SSH host, then call the existing server script with the SHA |
| Cleanup (L2.10) | Log out and clear this job's workspace. Job records stay in Jenkins home, subject to retention |

Jenkins credentials supply the Docker Hub login, SSH key, VM IP and verified host key file (L2.9). The VM generates its database password locally, outside Git. The job runs one build at a time, times out after 15 minutes and keeps up to 100 builds (L2.10).

## Decision log

1. The frontend calls /api on the same origin. The browser needs no internal Docker hostnames.
2. Separate build stages keep build files out of runtime images. The app processes run as non-root users.
3. The worker needs no HTTP port. Its 20-second heartbeat allows several idle five-second polls.
4. The API uses a two-second deadline so Docker's five-second probe can receive a 503.
5. Shared database volumes keep orders across a slot change. Schema changes must work with both versions.
6. Redis append-only storage helps recover queued events after restarts. It cannot recover an event lost after a pop.
7. Nginx limits API traffic to 10 requests per second per client IP with a burst of 20. This allows several clicks alongside five-second polling. It needs tuning for shared campus IPs.
8. A SHA identifies the release. The pipeline also pushes latest, but deploy.sh rejects it.
9. The new API and frontend must pass checks before the old worker stops. Queue processing pauses briefly to avoid two worker versions consuming together.
10. Keep the old web containers until the gateway reports the expected SHA. Failed candidate logs stay on the host for diagnosis.
11. The Jenkins job on the laptop keeps the build history and saves VM resources. New pushes depend on laptop availability.

### Registry upload failure (L2.6, L3.6a)

On 23 December 2026, Jenkins build #22 timed out waiting for Docker Hub response headers while uploading an API layer. Jenkins skipped Deploy and ran cleanup. Public version checks returned `264939d` before and after a series of DNS and HTTP timeouts. No switch occurred. The cause of those timeouts is unconfirmed. This incident covers an upload failure. The separate VM pull test below uses a simulated registry failure.

The pipeline now pushes all three SHA tags before updating latest. Each failed upload gets two retries after 10 and 20 seconds within the existing 15-minute job timeout. An exhausted retry budget stops the job before deployment.

## Firewall (L3.4)

The Azure inbound rules allow HTTP and HTTPS on ports 80 and 443. Port 22 accepts connections from changing hotspot IPs. Both keys use azureuser. The [effective SSH settings](docs/recovery-24.txt) for the tested connection enabled public keys and disabled password and keyboard-interactive login. The administrator key opens a shell. The restricted Jenkins key only permits beacon-check and beacon-deploy with a SHA. An IP allowlist would further reduce exposure where a stable source IP is available. See [Azure setup](docs/azure.md).

## Verification and failure drills (L3.1–L3.6)

Run `npm run lint` and `npm test` in each service directory. Run `bash tests/deploy.sh` from the root with Bash, jq and flock.

The [Azure recovery log](docs/recovery-24.txt) records the worker and reboot drills on 23 December 2026. The deployment monitor and reboot drill cover different time windows.

| Failure | Observed result | Response |
|---|---|---|
| Registry unavailable (L3.6a) | Build #22 timed out uploading and skipped Deploy. In the [simulated pull failure](docs/deploy-simulation.txt), the active slot stayed unchanged. | Retry uploads twice. Pull all candidate images before stopping the old worker or switching traffic. |
| VM reboot (L3.6b) | Five probes failed, including a 502. After 49 seconds the boot ID had changed, HTTPS and health passed, release `039c65e` was live and order #5 still showed preparing. All five containers were healthy. | Docker and Nginx start at boot. Restart policies recovered services and the Postgres volume preserved the order. A single VM still has downtime on reboot. |
| Worker crash (L3.6c) | After terminating the green worker process, the restart count rose from 0 to 1 and the worker was healthy after 12 seconds. | Docker restarted it automatically under `unless-stopped`. The order had already reached preparing, so this did not exercise a crash mid-message. |
| Wrong release (L2.8, simulated) | A wrong gateway SHA triggered a return to blue and a restart of the original worker. | Keep the previous slot until smoke checks pass. No live rollback was forced. |

### Azure release evidence

On 23 December 2026 (IST), [Beacon](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/) served release `039c65e` after Jenkins build #24. The public HTTPS endpoints returned these results.

| Endpoint | Response |
|---|---|
| [/health](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/health) | `{"status":"ok"}` |
| [/version](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/version) | `{"commit":"039c65e","buildTime":"2026-12-23T10:27:26Z","author":"yashraj844"}` |

These values document build #24. A later manual build deployed `2291fbc`, confirmed through /version on 23 December. The temporary tunnel had restarted and that push did not trigger Jenkins. Build #24 is the automatic delivery evidence. A future push requires a running tunnel and a working GitHub delivery. To measure continuity, start the watcher before the next push and stop it with Ctrl+C after the new commit appears consistently.

```bash
url=https://orbit-beacon-yash844.eastasia.cloudapp.azure.com
bash scripts/watch.sh "$url" | tee /tmp/beacon-rollout.log
```

Record both commit IDs, any FAILED or INVALID samples, and the corresponding Jenkins build number and trigger. Save the build log with secrets redacted. Run `bash scripts/smoke.sh "$url" NEW_SHA` with the new seven-character commit ID to check the order flow. This creates one demo order.

### Build #24 (L3.3, L3.5)

The [Jenkins console excerpt](docs/jenkins-24.txt) confirms a GitHub push started the pipeline and green went live. The run ended with `Finished: SUCCESS` after removal of the old blue containers. The [first 206 consecutive public version checks](docs/rollout-24.txt) span 10:26:41–10:30:26 UTC on 23 December 2026. The first 125 returned `264939d` through 10:28:54. The next 81 returned `039c65e` starting at 10:28:55. No sampled request failed. Polling cannot exclude outages between requests or demonstrate uninterrupted worker processing.

[Seven simulated deployment scenarios](docs/deploy-simulation.txt) passed locally using `bash tests/deploy.sh`. The registry simulation recorded a single pull attempt and no switch. The gateway simulation returned a wrong SHA after switching to green. The deployment script switched back to blue and restarted its worker. These checks used mock services.

For the build #24 demo VM only, run `bash scripts/verify-release.sh` on the Jenkins laptop while green serves 039c65e. It collects selected console markers and checks SSH settings. Press Enter to stop there. Only type DRILL during a maintenance window with no active jobs or real orders. It creates one demo order, kills the green worker process and checks automatic recovery before rebooting the VM. Expect a temporary outage. The laptop records the changed boot ID check, time to observed recovery, order persistence and service status under ~/beacon-proof.*. Review the logs before sharing.

### Teardown after evaluation

Keep the public URL available through evaluation. Afterwards, disable the GitHub webhook and stop the tunnel. Back up required data before removing any Azure resources. For local Compose, run `docker compose down` in the repo root to retain named volumes.

### Known limitations

- A first deployment has no previous slot. A single VM also cannot serve traffic through its own reboot. A second host would address this at extra cost.
- Postgres and Redis update separately. A failed enqueue or a worker crash after a pop can leave an order at `placed`. For this demo I kept one worker. For real orders I would add a durable outbox and retry-safe processing.
- At higher traffic, check queue depth, worker throughput and database connections before changing limits. Shared campus IPs can hit the rate limit together.
- The temporary tunnel needs manual upkeep. A stable webhook hostname and an always-on controller would reduce missed builds. Protect Jenkins backups and avoid publishing raw logs because both can contain credentials.

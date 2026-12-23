# Beacon | Spider DevOps

Beacon is a small order board. The API saves each order in Postgres and queues its ID in Redis. The worker picks it up, estimates the delivery time and updates the order to `preparing`. Refreshing the page reads that updated row.

## Run the six services locally (L1.1–L1.4, L1.7, L1.8)

From the repo root on Linux, with Git, Docker Compose v2, OpenSSL, curl and jq installed:

```bash
bash scripts/local.sh
bash scripts/smoke.sh
```

Open http://127.0.0.1:8090. The first command creates a private .env if missing, builds the images with Git metadata and waits for all services. The second creates a demo order and waits for the worker. If HTTP_PORT changes, pass the URL to smoke.sh. Use an ordinary clone with Git history. The scripts read the commit from HEAD.

Only Nginx publishes a local port. Postgres runs the numbered SQL files once on a fresh volume. Existing volumes keep their data and passwords. Use `docker compose down` to stop the stack. Avoid the volume removal flag. The Jenkins job and host deployment are separate from this Compose project.

## What I checked (L0.1–L0.3)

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
    Tunnel --> Jenkins[Existing laptop Jenkins]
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

## Jenkins (L2.1–L2.10)

See [Jenkins setup and Cloudflare webhook](docs/jenkins.md) and [new VM setup](docs/azure.md). I chose a declarative pipeline because the order and failure conditions are visible in one file.

| Stage | Purpose |
|---|---|
| Lint and Test | Run Node syntax checks and the three test suites. The lint scripts check syntax only |
| Secret Scan | Gitleaks reads Git history with redaction enabled |
| Deployment checks | Validate shell syntax and run mocked release scenarios where jq is installed |
| Build Images | Use one short SHA and inject the API build time and GitHub username |
| Image Scan | Trivy exits with an error on HIGH or CRITICAL findings |
| Push Images | Authenticate with the Jenkins credential and push to Docker Hub |
| Deploy | Verify the SSH host, then call the existing server script with the SHA |
| Cleanup | Log out and clear this job's workspace. Job records stay in Jenkins home, subject to retention |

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

On 23 December 2026, Jenkins build #22 timed out waiting for Docker Hub response headers while uploading an API layer. Jenkins skipped Deploy and ran cleanup. Public version checks returned `264939d` before and after a series of DNS and HTTP timeouts. No switch occurred. The cause of those timeouts is unconfirmed. This incident covers an upload failure. A VM pull failure still needs a separate drill.

The pipeline now pushes all three SHA tags before updating latest. Each failed upload gets two retries after 10 and 20 seconds within the existing 15-minute job timeout. An exhausted retry budget stops the job before deployment.

## Firewall (L3.4)

Allow public HTTP and HTTPS on 80 and 443. The last Azure screenshot showed port 22 open to any source. Confirm key-only authentication for both the admin and deployment accounts before marking this complete. With a changing laptop IP, key-only SSH keeps Jenkins reachable while blocking password logins. Restrict the source IP as well when practical. See [Azure setup](docs/azure.md).

## Verification and remaining work (L3.1–L3.6)

Run `npm run lint` and `npm test` from each service directory. Run `bash tests/deploy.sh` from the root with Bash, jq and flock. The latter replaces Docker, curl and the switching command with test doubles. It does not test real downtime.

| Failure | Expected behaviour | Evidence still needed |
|---|---|---|
| Registry unavailable | Pull fails before touching the active slot | Block registry access in a controlled test and record old SHA and HTTP responses |
| VM reboot | Enabled Nginx and Docker plus unless-stopped policies bring services back. Startup can briefly return errors | Measure time to healthy and check previously created orders |
| Container crash | Docker restarts an exited process. A running unhealthy process needs intervention | Capture restart count and check order recovery |
| Wrong SHA or unhealthy release | Reject before switching or restore the old upstream on a failed gateway check | Capture the build failure and confirm the public SHA stayed unchanged |

### Azure release evidence

On 23 December 2026 (IST), [Beacon](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/) served release `039c65e` after Jenkins build #24. The public HTTPS endpoints returned these results.

| Endpoint | Response |
|---|---|
| [/health](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/health) | `{"status":"ok"}` |
| [/version](https://orbit-beacon-yash844.eastasia.cloudapp.azure.com/version) | `{"commit":"039c65e","buildTime":"2026-12-23T10:27:26Z","author":"yashraj844"}` |

The public checks confirm the release at one point in time. To measure continuity, start the watcher before the next push and stop it with Ctrl+C after the new commit appears consistently.

```bash
url=https://orbit-beacon-yash844.eastasia.cloudapp.azure.com
bash scripts/watch.sh "$url" | tee /tmp/beacon-rollout.log
```

Record both commit IDs, any FAILED or INVALID samples, and the corresponding Jenkins build number and trigger. Save the build log with secrets redacted. Run `bash scripts/smoke.sh "$url" NEW_SHA` with the new seven-character commit ID to check the order flow. This creates one demo order.

### Build #24 (L3.3, L3.5)

The Jenkins console ended with `Finished: SUCCESS` after removal of the old blue containers. The [first 206 consecutive public version checks](docs/rollout-24.txt) span 10:26:41–10:30:26 UTC on 23 December 2026. The first 125 returned `264939d` through 10:28:54. The next 81 returned `039c65e` starting at 10:28:55. No sampled request failed. Polling cannot exclude outages between requests or demonstrate uninterrupted worker processing.

[Seven simulated deployment scenarios](docs/deploy-simulation.txt) passed locally using `bash tests/deploy.sh`. The registry simulation recorded a single pull attempt and no switch. The gateway simulation returned a wrong SHA after switching to green. The deployment script switched back to blue and restarted its worker. These checks used mock services.

For the build #24 demo VM only, run `bash scripts/verify-release.sh` on the Jenkins laptop while green serves 039c65e. It collects selected console markers and checks SSH settings. Press Enter to stop there. Only type DRILL during a maintenance window with no active jobs or real orders. It creates one demo order, kills the green worker process and checks automatic recovery before rebooting the VM. Expect a temporary outage. The laptop records the changed boot ID check, time to observed recovery, order persistence and service status under ~/beacon-proof.*. Review the logs before sharing.

Attach the redacted Jenkins trigger and stage logs and record the remaining live failure drills.

### Known limitations

A first deployment has no prior release to restore. The queue is not transactional with Postgres. A crash after removing a message can leave an order at placed. Use only demo data. No Terraform or Ansible application is claimed.

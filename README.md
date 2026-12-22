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

Run `bash scripts/image-sizes.sh` for an uncompressed comparison against 98dbe9f, the last pre-review commit. This baseline already used multi-stage images. The current API drops two unused packages. The frontend no longer runs Node cleanup in an Nginx image. Limits are 220 MiB for API, 200 for worker and 100 for frontend. Measurements pending a live Docker engine.

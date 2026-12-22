const fs = require('node:fs');
const heartbeat = '/tmp/beacon-worker-heartbeat';

if (!fs.existsSync(heartbeat)) {
  process.exit(1);
}

const lastUpdate = fs.statSync(heartbeat).mtimeMs;
const ageInSeconds = (Date.now() - lastUpdate) / 1000;

if (ageInSeconds < 20) {
  process.exit(0);
} else {
  process.exit(1);
}

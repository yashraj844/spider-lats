const fs = require('node:fs');
const { setTimeout: wait } = require('node:timers/promises');
const heartbeat = '/tmp/beacon-worker-heartbeat';
const { createClient } = require('redis');
const { Pool } = require('pg');
const { nextStatus, estimateEta } = require('./process');

const pool = new Pool({
  host: process.env.DB_HOST || 'localhost',
  port: Number(process.env.DB_PORT) || 5432,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  connectionTimeoutMillis: 2000,
  query_timeout: 3000,
});
pool.on('error', () => console.error('Idle PostgreSQL connection failed'));

const redis = createClient({ url: process.env.REDIS_URL || 'redis://localhost:6379' });
redis.on('error', () => console.error('Redis connection failed'));

async function handle(evt) {
  const eta = estimateEta(evt.distanceKm || 2);
  await pool.query('UPDATE orders SET status = $1, eta_minutes = $2 WHERE id = $3', [
    nextStatus('placed'),
    eta,
    evt.id,
  ]);
  console.log('Handled order', evt.id);
}

async function main() {
  fs.rmSync(heartbeat, { force: true });
  await redis.connect();
  console.log('Worker started');

  while (true) {
    try {
      // Check the DB before taking an order off the queue.
      await pool.query('SELECT 1');
      const order = await redis.brPop('order_events', 5);
      if (order) {
        await handle(JSON.parse(order.element));
      }

      // A completed poll with no orders also counts as progress.
      fs.writeFileSync(heartbeat, 'ok');
    } catch (error) {
      console.error('Worker cycle failed', error.code);
      await wait(2000);
    }
  }
}

main();

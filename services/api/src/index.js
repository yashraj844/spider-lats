const express = require('express');
const health = require('./health');

const config = require('./config');
const pool = require('./db');
const redis = require('./redis');
const { validateOrder, formatOrder } = require('./utils');

const app = express();
app.disable('x-powered-by');
app.use(express.json());

app.get('/health', health(pool, redis));

app.get('/api/orders', async (req, res) => {
  try {
    let sql = 'SELECT * FROM orders';
    const params = [];
    if (req.query.status) {
      sql += ' WHERE status = $1';
      params.push(req.query.status);
    }
    sql += ' ORDER BY id DESC LIMIT 100';
    const result = await pool.query(sql, params);
    res.json(result.rows.map(formatOrder));
  } catch (e) {
    res.status(500).json({ error: 'Order request failed' });
  }
});

app.get('/api/orders/:id', async (req, res) => {
  try {
    const result = await pool.query('SELECT * FROM orders WHERE id = $1', [req.params.id]);
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'not found' });
    }
    res.json(formatOrder(result.rows[0]));
  } catch (e) {
    res.status(500).json({ error: 'Order request failed' });
  }
});

app.post('/api/orders', async (req, res) => {
  const check = validateOrder(req.body);
  if (!check.ok) {
    return res.status(400).json({ error: check.error });
  }
  try {
    const data = req.body;
    const result = await pool.query(
      'INSERT INTO orders (customer, item) VALUES ($1, $2) RETURNING *',
      [data.customer, data.item]
    );
    const order = result.rows[0];
    await redis.lPush('order_events', JSON.stringify({ id: order.id, item: order.item, distanceKm: 2 }));
    res.status(201).json(formatOrder(order));
  } catch (e) {
    res.status(500).json({ error: 'Order request failed' });
  }
});

app.get('/version', (req, res) => {
  res.json({
    commit: process.env.GIT_SHA || 'unknown',
    buildTime: process.env.BUILD_TIME || 'unknown',
    author: process.env.GITHUB_USER || 'unknown',
  });
});

// Start HTTP first so /health can report 503 while Redis reconnects.
if (require.main === module) {
  app.listen(config.port, () => console.log('Beacon API listening on', config.port));
  redis.connect().catch(() => {
    console.error('Redis startup failed');
    process.exit(1);
  });
}

module.exports = app;

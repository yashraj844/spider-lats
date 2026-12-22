const { Pool } = require('pg');
const config = require('./config');

const pool = new Pool({
  ...config.db,
  connectionTimeoutMillis: 2000,
  query_timeout: 3000,
});
pool.on('error', () => console.error('Idle PostgreSQL connection failed'));

module.exports = pool;

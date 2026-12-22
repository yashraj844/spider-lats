const { createClient } = require('redis');
const config = require('./config');

const client = createClient({
  url: config.redisUrl,
  socket: { connectTimeout: 2000 },
  disableOfflineQueue: true,
});
client.on('error', () => console.error('Redis connection failed'));

module.exports = client;

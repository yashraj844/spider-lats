function health(pool, redis, timeoutMs = 2000) {
  return async (_req, res) => {
    let timer;
    res.set('Cache-Control', 'no-store');
    try {
      if (!redis.isReady) throw new Error('Redis unavailable');
      const [, pong] = await Promise.race([
        Promise.all([pool.query('SELECT 1'), redis.ping()]),
        new Promise((_, reject) => {
          timer = setTimeout(() => reject(new Error('Health check timed out')), timeoutMs);
        }),
      ]);
      if (pong !== 'PONG') throw new Error('Unexpected Redis response');
      res.status(200).json({ status: 'ok' });
    } catch {
      res.status(503).json({ status: 'unhealthy' });
    } finally {
      clearTimeout(timer);
    }
  };
}

module.exports = health;

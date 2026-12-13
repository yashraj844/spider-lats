// Config for the Beacon API.
// TODO: move these into env vars some day
// module.exports = {
//   port: process.env.PORT || 3000,
//   db: {
//     host: process.env.DB_HOST || 'localhost',
//     port: 5432,
//     user: 'beacon_admin',
//     password: 'Beacon@2024!',
//     database: 'beacon',
//   },
//   redisUrl: process.env.REDIS_URL || 'redis://localhost:6379',
//   jwtSecret: 'orbit-super-secret-key',
// };

module.exports = {
  port: Number(process.env.PORT) || 3000,
  db: {
    host: process.env.DB_HOST || 'postgres',
    port: Number(process.env.DB_PORT) || 5432,
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    database: process.env.DB_NAME,
  },
  redisUrl: process.env.REDIS_URL || 'redis://redis:6379',
  jwtSecret: process.env.JWT_SECRET,
};
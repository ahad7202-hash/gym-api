// MySQL connection pool (mysql2/promise).
const mysql = require('mysql2/promise');
require('dotenv').config();

// Where the database is:
//  - On this PC (XAMPP): DB_HOST / DB_USER / DB_PASSWORD / DB_NAME from .env (defaults below).
//  - Online (TiDB Cloud): DATABASE_URL = the connection string from TiDB, e.g.
//    mysql://user:password@gateway01.xxx.tidbcloud.com:4000/gym_db
//    Online connections are always encrypted (TLS).
function connectionSettings() {
  const url = process.env.DATABASE_URL;
  if (url) {
    const u = new URL(url);
    const host = u.hostname;
    return {
      host,
      port: Number(u.port || 4000),
      user: decodeURIComponent(u.username),
      password: decodeURIComponent(u.password),
      database: process.env.DB_NAME || decodeURIComponent(u.pathname.replace(/^\//, '')) || 'gym_db',
      ssl: { minVersion: 'TLSv1.2', rejectUnauthorized: true, servername: host },
      cloud: true,
    };
  }
  return {
    host: process.env.DB_HOST || '127.0.0.1',
    port: Number(process.env.DB_PORT || 3306),
    user: process.env.DB_USER || 'root',
    password: process.env.DB_PASSWORD || '',
    database: process.env.DB_NAME || 'gym_db',
    ssl: process.env.DB_SSL === 'true' ? { minVersion: 'TLSv1.2', rejectUnauthorized: true } : undefined,
    cloud: false,
  };
}

const { cloud, ...settings } = connectionSettings();
const isCloudDb = cloud;

const pool = mysql.createPool({
  ...settings,
  waitForConnections: true,
  connectionLimit: cloud ? 5 : 10,
  dateStrings: true,     // return DATE/DATETIME as plain strings ("2026-11-26")
  decimalNumbers: true,  // return DECIMAL as numbers
  connectTimeout: cloud ? 20000 : 10000, // give up connecting after 10 s (20 s online)
  enableKeepAlive: true, // detect dead connections (after sleep / MySQL restart)
  keepAliveInitialDelay: 10000,
  maxIdle: 3,
  idleTimeout: 60000,    // drop idle connections after 1 minute so stale ones are not reused
});

// Use Bangladesh time in SQL (NOW(), CURDATE()) - online databases run on UTC.
const DB_TIMEZONE = process.env.DB_TIMEZONE || '+06:00';
pool.pool.on('connection', (conn) => {
  conn.query(`SET time_zone = '${DB_TIMEZONE.replace(/[^0-9:+-]/g, '')}'`);
});

// Every query gets a 10 s time limit so a stuck database can never hang a request forever.
const QUERY_TIMEOUT = 10000;
const withTimeout = (sql) => (typeof sql === 'string' ? { sql, timeout: QUERY_TIMEOUT } : { timeout: QUERY_TIMEOUT, ...sql });
const poolQuery = pool.query.bind(pool);
pool.query = (sql, params) => poolQuery(withTimeout(sql), params);
const getConnection = pool.getConnection.bind(pool);
pool.getConnection = async () => {
  const conn = await getConnection();
  const connQuery = conn.query.bind(conn);
  conn.query = (sql, params) => connQuery(withTimeout(sql), params);
  return conn;
};

// Run `fn(conn)` inside a transaction; commits on success, rolls back on error.
async function withTransaction(fn) {
  const conn = await pool.getConnection();
  try {
    await conn.beginTransaction();
    const result = await fn(conn);
    await conn.commit();
    return result;
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

module.exports = { pool, withTransaction, isCloudDb };

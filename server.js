// Gym Management System - REST API entry point.
require('dotenv').config();
const express = require('express');
const cors = require('cors');
const os = require('os');
const { pool } = require('./config/db');
const { authenticate } = require('./middleware/auth');
const { startJobs } = require('./jobs/expiry');
const { exercises, workouts, progress, sessions, ensureSessionsTable } = require('./routes/workouts');
const { expenses, notifications } = require('./routes/misc');

// The login-token secret: from .env (JWT_SECRET) if set; otherwise it is created once
// and kept in the database (table app_settings), so logins stay valid across restarts
// - also online, where the server's own files are wiped whenever it sleeps.
async function loadJwtSecret() {
  if (process.env.JWT_SECRET) return;
  try {
    await pool.query(`CREATE TABLE IF NOT EXISTS app_settings (
      name  VARCHAR(64) PRIMARY KEY,
      value TEXT NOT NULL
    ) ENGINE=InnoDB`);
    const [[row]] = await pool.query("SELECT value FROM app_settings WHERE name = 'jwt_secret'");
    if (row) {
      process.env.JWT_SECRET = row.value;
      return;
    }
    const fresh = require('crypto').randomBytes(32).toString('hex');
    await pool.query("INSERT IGNORE INTO app_settings (name, value) VALUES ('jwt_secret', ?)", [fresh]);
    const [[saved]] = await pool.query("SELECT value FROM app_settings WHERE name = 'jwt_secret'");
    process.env.JWT_SECRET = saved.value;
  } catch (e) {
    // Database not reachable yet: use a file on this PC instead (old behaviour).
    const fs = require('fs');
    const path = require('path');
    const secretFile = path.join(__dirname, 'config', 'jwt-secret.txt');
    if (!fs.existsSync(secretFile)) fs.writeFileSync(secretFile, require('crypto').randomBytes(32).toString('hex'));
    process.env.JWT_SECRET = fs.readFileSync(secretFile, 'utf8').trim();
    console.error('  Login key            : from file (database not reachable:', e.message + ')');
  }
}

const app = express();
app.use(cors());
app.use(express.json({ limit: '1mb' }));
app.use((req, res, next) => {
  res.setTimeout(20000, () => {
    if (!res.headersSent) res.status(503).json({ message: 'The server is busy. Please try again.' });
  });
  next();
});
// Log each request with how long it took (helps find slow or stuck requests).
app.use((req, res, next) => {
  const t = Date.now();
  res.on('finish', () => {
    const ms = Date.now() - t;
    if (ms > 3000 || res.statusCode >= 500) console.log(new Date().toISOString(), req.method, req.originalUrl, res.statusCode, `${ms}ms`);
  });
  next();
});

app.get('/api/health', async (req, res) => {
  try {
    await pool.query('SELECT 1');
    res.json({ service: 'gym-api', status: 'ok', database: 'connected' });
  } catch (e) {
    res.status(500).json({ service: 'gym-api', status: 'error', database: e.message });
  }
});

// Web version of the app (built with "flutter build web"): open http://<PC address>:3000/ in a browser.
const webDir = require('path').join(__dirname, '..', 'gym_app', 'build', 'web');
if (require('fs').existsSync(webDir)) app.use(express.static(webDir));

app.use('/api/auth', require('./routes/auth'));

// Everything below requires a valid login token.
app.use('/api', authenticate);
app.use('/api/members', require('./routes/members'));
app.use('/api/trainers', require('./routes/trainers'));
app.use('/api/plans', require('./routes/plans'));
app.use('/api/memberships', require('./routes/memberships'));
app.use('/api/payments', require('./routes/payments'));
app.use('/api/attendance', require('./routes/attendance'));
app.use('/api/exercises', exercises);
app.use('/api/workouts', workouts);
app.use('/api/progress', progress);
app.use('/api/workout-sessions', sessions);
app.use('/api/expenses', expenses);
app.use('/api/notifications', notifications);
app.use('/api/reports', require('./routes/reports'));

app.use((req, res) => res.status(404).json({ message: `Not found: ${req.method} ${req.originalUrl}` }));

// Central error handler: known errors keep their status; others become 500.
// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  if (err.type === 'entity.parse.failed') return res.status(400).json({ message: 'Invalid JSON body' });
  if (err.code === 'ER_DUP_ENTRY') return res.status(409).json({ message: 'This record already exists' });
  if (err.code === 'ER_CHECK_CONSTRAINT_VIOLATED' || err.code === 'ER_CONSTRAINT_FAILED') {
    return res.status(400).json({ message: 'Invalid value: ' + err.sqlMessage });
  }
  if (err.code === 'ECONNREFUSED') return res.status(503).json({ message: 'Database is not running. Start MySQL in XAMPP.' });
  const status = err.status || 500;
  if (status >= 500) console.error(err);
  res.status(status).json({ message: status >= 500 ? 'Server error. Please try again.' : err.message });
});

// Watchdog: every 30 s check the database answers. After 3 failures in a row,
// exit so server_loop.bat restarts the API with fresh connections.
function startWatchdog() {
  let failures = 0;
  setInterval(async () => {
    try {
      await pool.query('SELECT 1');
      if (failures) console.log(new Date().toISOString(), 'Database answering again');
      failures = 0;
    } catch (e) {
      failures += 1;
      console.error(new Date().toISOString(), `Database check failed (${failures}/3):`, e.message);
      if (failures >= 3) {
        console.error(new Date().toISOString(), 'Restarting the API to recover.');
        process.exit(1);
      }
    }
  }, 30000).unref();
}

// Every request gets an answer within 20 s, even if something is stuck.
// (Registered before the routes in effect because Express runs it per request.)

// Log unexpected errors instead of crashing the whole server.
process.on('unhandledRejection', (e) => console.error(new Date().toISOString(), 'Unhandled error:', e));
process.on('uncaughtException', (e) => console.error(new Date().toISOString(), 'Uncaught error:', e));

const PORT = Number(process.env.PORT || 3000);
let server;
loadJwtSecret().finally(() => {
server = app.listen(PORT, '0.0.0.0', async () => {
  const ips = Object.values(os.networkInterfaces()).flat().filter((i) => i && i.family === 'IPv4' && !i.internal).map((i) => i.address);
  console.log(`Gym API running on http://localhost:${PORT}/api`);
  console.log('  Android emulator URL : http://10.0.2.2:' + PORT + '/api');
  ips.forEach((ip) => console.log(`  Phone on same Wi-Fi : http://${ip}:${PORT}/api`));
  try {
    await pool.query('SELECT 1');
    console.log('  Database             : connected');
    await ensureSessionsTable().catch((e) => console.error('  workout_sessions table:', e.message));
    startJobs();
    startWatchdog();
  } catch (e) {
    console.error('  Database             : NOT connected -', e.message);
    console.error('  -> Start MySQL in XAMPP, then run "npm run setup" once.');
  }
});
server.on('error', (e) => {
  if (e.code === 'EADDRINUSE') console.error(`Port ${PORT} is already in use - the Gym API is probably already running.`);
  else console.error(e);
  process.exit(1);
});
});

// Auto-discovery: phones on the same Wi-Fi send "GYM_API_DISCOVER" to UDP port 3001
// (broadcast). We answer so the app can find this PC without anyone typing an IP address.
const DISCOVERY_PORT = Number(process.env.DISCOVERY_PORT || 3001);
try {
  const dgram = require('dgram');
  const udp = dgram.createSocket({ type: 'udp4', reuseAddr: true });
  udp.on('message', (msg, rinfo) => {
    if (msg.toString().trim() !== 'GYM_API_DISCOVER') return;
    const reply = Buffer.from(JSON.stringify({ service: 'gym-api', port: PORT }));
    udp.send(reply, rinfo.port, rinfo.address);
  });
  udp.on('error', (e) => console.error('  Auto-discovery      : off -', e.message));
  udp.bind(DISCOVERY_PORT, '0.0.0.0', () => console.log(`  Auto-discovery      : on (UDP ${DISCOVERY_PORT})`));
} catch (e) {
  console.error('  Auto-discovery      : off -', e.message);
}


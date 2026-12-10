// One-time copy: your gym data on this PC (XAMPP MySQL) -> the online database (TiDB Cloud).
// Run with 12_copy_to_cloud.bat. You paste the TiDB connection string when asked;
// it is used only for this copy and is not saved anywhere.
const fs = require('fs');
const path = require('path');
const readline = require('readline');
const mysql = require('mysql2/promise');
const { pool: local } = require('../config/db');

const LOG = path.join(__dirname, '..', '..', 'copy_log.txt');
const log = (m) => {
  console.log(m);
  fs.appendFileSync(LOG, m + '\n');
};

// Parents before children (foreign keys).
const ORDER = [
  'users', 'trainers', 'members', 'membership_plans', 'memberships', 'payments', 'attendance',
  'exercises', 'workout_plans', 'workout_exercises', 'progress_records', 'password_resets',
  'workout_sessions', 'notifications', 'expenses', 'audit_logs',
];

function ask(q) {
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  return new Promise((res) => rl.question(q, (a) => { rl.close(); res(a.trim()); }));
}

(async () => {
  fs.writeFileSync(LOG, `==== Copy to cloud ${new Date().toISOString()} ====\n`);
  console.log('\nPaste the TiDB connection string (starts with mysql://) and press Enter.');
  console.log('Tip: right-click in this window to paste.\n');
  const url = process.env.CLOUD_DATABASE_URL || (await ask('Connection string: '));
  if (!/^mysql:\/\//.test(url)) {
    log('STOPPED: that does not look like a connection string (it must start with mysql://).');
    process.exit(1);
  }
  const u = new URL(url);
  const cloud = await mysql.createConnection({
    host: u.hostname,
    port: Number(u.port || 4000),
    user: decodeURIComponent(u.username),
    password: decodeURIComponent(u.password),
    ssl: { minVersion: 'TLSv1.2', rejectUnauthorized: true, servername: u.hostname },
    connectTimeout: 30000,
    multipleStatements: false,
    dateStrings: true,
  });
  log(`Connected to the online database at ${u.hostname}`);
  await cloud.query("SET time_zone = '+06:00'");
  await cloud.query('CREATE DATABASE IF NOT EXISTS gym_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci');
  await cloud.query('USE gym_db');

  // 1) Tables (same schema as on this PC)
  const schema = fs.readFileSync(path.join(__dirname, '..', 'database', 'schema.sql'), 'utf8')
    .split('\n').filter((l) => !/^\s*--/.test(l)).join('\n');
  for (const stmt of schema.split(';').map((x) => x.trim()).filter(Boolean)) {
    if (/^(CREATE DATABASE|USE )/i.test(stmt)) continue;
    await cloud.query(stmt);
  }
  log('Tables created.');

  // 2) Data
  const [localTables] = await local.query('SHOW TABLES');
  const have = new Set(localTables.map((r) => Object.values(r)[0]));
  await cloud.query('SET FOREIGN_KEY_CHECKS = 0');
  for (const t of [...ORDER].reverse()) if (have.has(t)) await cloud.query(`DELETE FROM \`${t}\``);
  let total = 0;
  for (const t of ORDER) {
    if (!have.has(t)) {
      log(`  ${t.padEnd(18)} (not on this PC - skipped)`);
      continue;
    }
    const [rows] = await local.query(`SELECT * FROM \`${t}\``);
    for (let i = 0; i < rows.length; i += 200) {
      const batch = rows.slice(i, i + 200);
      const cols = Object.keys(batch[0]);
      const sql = `INSERT INTO \`${t}\` (${cols.map((c) => `\`${c}\``).join(',')}) VALUES ?`;
      await cloud.query(sql, [batch.map((r) => cols.map((c) => r[c]))]);
    }
    total += rows.length;
    log(`  ${t.padEnd(18)} ${rows.length} rows`);
  }
  await cloud.query('SET FOREIGN_KEY_CHECKS = 1');

  // 3) Check
  const [[u1]] = await cloud.query('SELECT COUNT(*) AS n FROM users');
  log(`Done: ${total} rows copied. Users online now: ${u1.n}.`);
  log('==== OK ====');
  await cloud.end();
  await local.end();
  process.exit(0);
})().catch((e) => {
  log('FAILED: ' + e.message);
  process.exit(1);
});

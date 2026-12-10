// Authentication: login, sign-up, profile, change password, FORGOT PASSWORD.
// FR-01 login/logout, FR-02 role-based access.
const router = require('express').Router();
const bcrypt = require('bcryptjs');
const crypto = require('crypto');
const { isMailConfigured, sendResetCode } = require('../services/mailer');
const { pool, withTransaction } = require('../config/db');
const { authenticate, signToken } = require('../middleware/auth');
const { asyncHandler, requireFields, HttpError, audit, notify, isValidEmail } = require('../utils/helpers');

const MAX_FAILED = 5;        // wrong passwords before the account is locked
const LOCK_MINUTES = 15;     // how long it stays locked
const CODE_MINUTES = 10;     // how long a reset code is valid
const MAX_CODE_ATTEMPTS = 5; // wrong codes allowed per reset request
const MAX_CODES_PER_15_MIN = 3;

// The reset-code table is created automatically the first time it is needed.
let resetTableReady = false;
async function ensureResetTable() {
  if (resetTableReady) return;
  await pool.query(`CREATE TABLE IF NOT EXISTS password_resets (
    id         INT AUTO_INCREMENT PRIMARY KEY,
    user_id    INT NOT NULL,
    code_hash  VARCHAR(255) NOT NULL,
    expires_at DATETIME NOT NULL,
    attempts   INT NOT NULL DEFAULT 0,
    used       TINYINT(1) NOT NULL DEFAULT 0,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_reset_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
    INDEX idx_reset_user (user_id, used, expires_at)
  ) ENGINE=InnoDB`);
  resetTableReady = true;
}

async function profileFor(userId) {
  const [[u]] = await pool.query(
    `SELECT u.id, u.name, u.email, u.phone, u.role, m.id AS member_id, t.id AS trainer_id
       FROM users u
       LEFT JOIN members m  ON m.user_id = u.id AND m.is_deleted = 0
       LEFT JOIN trainers t ON t.user_id = u.id
      WHERE u.id = ?`,
    [userId]
  );
  return u;
}

// POST /api/auth/login  { email, password }
router.post('/login', asyncHandler(async (req, res) => {
  requireFields(req.body, ['email', 'password']);
  const email = String(req.body.email).trim().toLowerCase();
  const [rows] = await pool.query(
    'SELECT id, password_hash, is_active, (locked_until IS NOT NULL AND locked_until > NOW()) AS is_locked FROM users WHERE email = ?',
    [email]
  );
  const user = rows[0];
  if (!user || !user.is_active) throw new HttpError(401, 'Invalid email or password');
  if (user.is_locked) throw new HttpError(423, `Too many failed attempts. Try again in ${LOCK_MINUTES} minutes.`);

  const ok = await bcrypt.compare(String(req.body.password), user.password_hash);
  if (!ok) {
    await pool.query(
      `UPDATE users SET failed_attempts = failed_attempts + 1,
              locked_until = IF(failed_attempts >= ?, DATE_ADD(NOW(), INTERVAL ? MINUTE), NULL)
        WHERE id = ?`,
      [MAX_FAILED, LOCK_MINUTES, user.id]
    );
    throw new HttpError(401, 'Invalid email or password');
  }
  await pool.query('UPDATE users SET failed_attempts = 0, locked_until = NULL WHERE id = ?', [user.id]);

  const profile = await profileFor(user.id);
  if (profile.role === 'member' && !profile.member_id) throw new HttpError(401, 'This member account has been removed');
  const token = signToken({
    id: profile.id,
    role: profile.role,
    name: profile.name,
    member_id: profile.member_id || null,
    trainer_id: profile.trainer_id || null,
  });
  await audit(pool, profile.id, 'login', 'users', profile.id);
  res.json({ token, user: profile });
}));

// POST /api/auth/register  { name, email, phone, password }
// Public sign-up. Always creates a MEMBER account (never admin/trainer) so nobody
// can give themselves staff access. Trainers are added by an admin.
router.post('/register', asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['name', 'email', 'password']);
  const email = String(b.email).trim().toLowerCase();
  if (!isValidEmail(email)) throw new HttpError(400, 'Please enter a valid email address');
  if (String(b.password).length < 6) throw new HttpError(400, 'Password must be at least 6 characters');

  const userId = await withTransaction(async (conn) => {
    const [exists] = await conn.query('SELECT id FROM users WHERE email = ?', [email]);
    if (exists.length) throw new HttpError(409, 'An account with this email already exists. Please log in.');
    const hash = await bcrypt.hash(String(b.password), 10);
    const [u] = await conn.query(
      "INSERT INTO users (name, email, phone, password_hash, role) VALUES (?,?,?,?,'member')",
      [String(b.name).trim(), email, b.phone ? String(b.phone).trim() : null, hash]
    );
    const [m] = await conn.query('INSERT INTO members (user_id, join_date) VALUES (?, CURDATE())', [u.insertId]);
    await audit(conn, u.insertId, 'register', 'members', m.insertId, email);
    await notify(conn, u.insertId, 'Welcome!', 'Your account is ready. Visit the front desk to choose a membership plan.', 'info');
    const [admins] = await conn.query("SELECT id FROM users WHERE role = 'admin' AND is_active = 1");
    for (const a of admins) {
      await notify(conn, a.id, 'New member signed up', `${String(b.name).trim()} (${email}) created an account and needs a membership plan.`, 'info');
    }
    return u.insertId;
  });

  const profile = await profileFor(userId);
  const token = signToken({
    id: profile.id, role: profile.role, name: profile.name, member_id: profile.member_id, trainer_id: null,
  });
  res.status(201).json({ token, user: profile });
}));

// GET /api/auth/me
router.get('/me', authenticate, asyncHandler(async (req, res) => {
  const profile = await profileFor(req.user.id);
  if (!profile) throw new HttpError(404, 'User not found');
  res.json(profile);
}));

// PUT /api/auth/profile { name, phone }
router.put('/profile', authenticate, asyncHandler(async (req, res) => {
  requireFields(req.body, ['name']);
  await pool.query('UPDATE users SET name = ?, phone = ? WHERE id = ?', [
    String(req.body.name).trim(), req.body.phone || null, req.user.id,
  ]);
  res.json(await profileFor(req.user.id));
}));

// PUT /api/auth/password { current_password, new_password }
router.put('/password', authenticate, asyncHandler(async (req, res) => {
  requireFields(req.body, ['current_password', 'new_password']);
  if (String(req.body.new_password).length < 6) throw new HttpError(400, 'New password must be at least 6 characters');
  const [[u]] = await pool.query('SELECT password_hash FROM users WHERE id = ?', [req.user.id]);
  if (!u || !(await bcrypt.compare(String(req.body.current_password), u.password_hash))) {
    throw new HttpError(400, 'Current password is incorrect');
  }
  const hash = await bcrypt.hash(String(req.body.new_password), 10);
  await pool.query('UPDATE users SET password_hash = ? WHERE id = ?', [hash, req.user.id]);
  await audit(pool, req.user.id, 'change_password', 'users', req.user.id);
  res.json({ message: 'Password changed' });
}));

// ------------------------------------------------------------------
// FORGOT PASSWORD - step 1
// POST /api/auth/forgot-password  { email }
// Emails a 6-digit code (valid 10 minutes). The answer is the same whether or
// not the email exists, so nobody can use this to find out who is a member.
// ------------------------------------------------------------------
router.post('/forgot-password', asyncHandler(async (req, res) => {
  requireFields(req.body, ['email']);
  const email = String(req.body.email).trim().toLowerCase();
  if (!isValidEmail(email)) throw new HttpError(400, 'Please enter a valid email address');
  await ensureResetTable();
  const emailOn = isMailConfigured();
  const answer = {
    message: emailOn
      ? `If an account with this email exists, a 6-digit code has been sent. It is valid for ${CODE_MINUTES} minutes.`
      : `Email is not set up on the server yet, so the code was not emailed. Ask the gym admin for your 6-digit code (valid ${CODE_MINUTES} minutes).`,
    email_sent: emailOn,
  };

  const [[user]] = await pool.query('SELECT id, name, email FROM users WHERE email = ? AND is_active = 1', [email]);
  if (!user) return res.json(answer);

  // Limit how many codes can be requested (stops email spam).
  const [[recent]] = await pool.query(
    'SELECT COUNT(*) AS n FROM password_resets WHERE user_id = ? AND created_at > DATE_SUB(NOW(), INTERVAL 15 MINUTE)',
    [user.id]
  );
  if (recent.n >= MAX_CODES_PER_15_MIN) return res.json(answer);

  const code = String(crypto.randomInt(0, 1000000)).padStart(6, '0');
  await pool.query('UPDATE password_resets SET used = 1 WHERE user_id = ? AND used = 0', [user.id]); // old codes stop working
  await pool.query(
    'INSERT INTO password_resets (user_id, code_hash, expires_at) VALUES (?, ?, DATE_ADD(NOW(), INTERVAL ? MINUTE))',
    [user.id, await bcrypt.hash(code, 10), CODE_MINUTES]
  );
  if (!emailOn) {
    // No email account configured: write the code to the server log for the admin.
    console.log(new Date().toISOString(), `PASSWORD RESET CODE for ${user.email}: ${code} (valid ${CODE_MINUTES} min)`);
    await audit(pool, user.id, 'forgot_password', 'users', user.id);
    return res.json(answer);
  }
  try {
    await sendResetCode(user.email, user.name, code, CODE_MINUTES);
  } catch (e) {
    console.error('Reset email failed:', e.message);
    throw new HttpError(502, 'Could not send the email right now. Please try again in a few minutes.');
  }
  await audit(pool, user.id, 'forgot_password', 'users', user.id);
  res.json(answer);
}));

// ------------------------------------------------------------------
// FORGOT PASSWORD - step 2
// POST /api/auth/reset-password  { email, code, new_password }
// ------------------------------------------------------------------
router.post('/reset-password', asyncHandler(async (req, res) => {
  requireFields(req.body, ['email', 'code', 'new_password']);
  const email = String(req.body.email).trim().toLowerCase();
  const code = String(req.body.code).trim();
  const newPassword = String(req.body.new_password);
  if (newPassword.length < 6) throw new HttpError(400, 'New password must be at least 6 characters');
  const invalid = new HttpError(400, 'The code is wrong or has expired. Please request a new code.');
  await ensureResetTable();

  const [[user]] = await pool.query('SELECT id FROM users WHERE email = ? AND is_active = 1', [email]);
  if (!user) throw invalid;
  const [[reset]] = await pool.query(
    'SELECT * FROM password_resets WHERE user_id = ? AND used = 0 AND expires_at > NOW() ORDER BY id DESC LIMIT 1',
    [user.id]
  );
  if (!reset || reset.attempts >= MAX_CODE_ATTEMPTS) throw invalid;

  const correct = /^\d{6}$/.test(code) && (await bcrypt.compare(code, reset.code_hash));
  if (!correct) {
    await pool.query('UPDATE password_resets SET attempts = attempts + 1 WHERE id = ?', [reset.id]);
    throw invalid;
  }

  await withTransaction(async (conn) => {
    await conn.query('UPDATE users SET password_hash = ?, failed_attempts = 0, locked_until = NULL WHERE id = ?', [
      await bcrypt.hash(newPassword, 10), user.id,
    ]);
    await conn.query('UPDATE password_resets SET used = 1 WHERE user_id = ?', [user.id]);
    await audit(conn, user.id, 'reset_password', 'users', user.id);
    await notify(conn, user.id, 'Password changed',
      'Your password was reset with an email code. If this was not you, contact the gym straight away.', 'info');
  });
  res.json({ message: 'Password changed. You can now log in with your new password.' });
}));

module.exports = router;

// FR-04 Trainer management (admin).
const router = require('express').Router();
const bcrypt = require('bcryptjs');
const { pool, withTransaction } = require('../config/db');
const { authorize } = require('../middleware/auth');
const { asyncHandler, requireFields, HttpError, isValidEmail, toNumber, audit, notify } = require('../utils/helpers');

// GET /api/trainers  (admin, or trainer for the dropdowns)
router.get('/', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  const [rows] = await pool.query(
    `SELECT t.id, u.id AS user_id, u.name, u.email, u.phone, u.is_active, t.specialization, t.experience_years,
            ${req.user.role === 'admin' ? 't.salary,' : ''} t.bio,
            (SELECT COUNT(*) FROM members m WHERE m.trainer_id = t.id AND m.is_deleted = 0) AS member_count
       FROM trainers t JOIN users u ON u.id = t.user_id
      WHERE u.is_active = 1
      ORDER BY u.name`
  );
  res.json(rows);
}));

// GET /api/trainers/:id
router.get('/:id', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  if (req.user.role === 'trainer' && req.user.trainer_id !== Number(req.params.id)) throw new HttpError(403, 'Not allowed');
  const [[t]] = await pool.query(
    `SELECT t.*, u.name, u.email, u.phone, u.is_active FROM trainers t JOIN users u ON u.id = t.user_id WHERE t.id = ?`,
    [req.params.id]
  );
  if (!t) throw new HttpError(404, 'Trainer not found');
  const [members] = await pool.query(
    `SELECT m.id, u.name, u.phone FROM members m JOIN users u ON u.id = m.user_id
      WHERE m.trainer_id = ? AND m.is_deleted = 0 ORDER BY u.name`,
    [req.params.id]
  );
  res.json({ ...t, members });
}));

// POST /api/trainers  (admin)
router.post('/', authorize('admin'), asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['name', 'email']);
  if (!isValidEmail(b.email)) throw new HttpError(400, 'Invalid email address');
  const password = String(b.password || '').trim() || 'trainer123';
  if (password.length < 6) throw new HttpError(400, 'Password must be at least 6 characters');
  const out = await withTransaction(async (conn) => {
    const email = String(b.email).trim().toLowerCase();
    const [exists] = await conn.query('SELECT id FROM users WHERE email = ?', [email]);
    if (exists.length) throw new HttpError(409, 'A user with this email already exists');
    const [u] = await conn.query(
      "INSERT INTO users (name, email, phone, password_hash, role) VALUES (?,?,?,?,'trainer')",
      [String(b.name).trim(), email, b.phone || null, await bcrypt.hash(password, 10)]
    );
    const [t] = await conn.query(
      'INSERT INTO trainers (user_id, specialization, experience_years, salary, bio) VALUES (?,?,?,?,?)',
      [u.insertId, b.specialization || null, toNumber(b.experience_years ?? 0, 'experience_years', { min: 0 }),
        toNumber(b.salary ?? 0, 'salary', { min: 0 }), b.bio || null]
    );
    await audit(conn, req.user.id, 'create', 'trainers', t.insertId, email);
    await notify(conn, u.insertId, 'Welcome!', `Welcome to the team, ${b.name}.`, 'info');
    return { id: t.insertId, user_id: u.insertId, default_password: b.password ? undefined : password };
  });
  res.status(201).json(out);
}));

// PUT /api/trainers/:id  (admin)
router.put('/:id', authorize('admin'), asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['name', 'email']);
  if (!isValidEmail(b.email)) throw new HttpError(400, 'Invalid email address');
  await withTransaction(async (conn) => {
    const [[t]] = await conn.query('SELECT * FROM trainers WHERE id = ?', [req.params.id]);
    if (!t) throw new HttpError(404, 'Trainer not found');
    const email = String(b.email).trim().toLowerCase();
    const [dup] = await conn.query('SELECT id FROM users WHERE email = ? AND id <> ?', [email, t.user_id]);
    if (dup.length) throw new HttpError(409, 'Another user already uses this email');
    await conn.query('UPDATE users SET name = ?, email = ?, phone = ? WHERE id = ?', [String(b.name).trim(), email, b.phone || null, t.user_id]);
    await conn.query(
      'UPDATE trainers SET specialization = ?, experience_years = ?, salary = ?, bio = ? WHERE id = ?',
      [b.specialization || null, toNumber(b.experience_years ?? 0, 'experience_years', { min: 0 }),
        toNumber(b.salary ?? 0, 'salary', { min: 0 }), b.bio || null, t.id]
    );
    if (b.password) {
      if (String(b.password).length < 6) throw new HttpError(400, 'Password must be at least 6 characters');
      await conn.query('UPDATE users SET password_hash = ? WHERE id = ?', [await bcrypt.hash(String(b.password), 10), t.user_id]);
    }
    await audit(conn, req.user.id, 'update', 'trainers', t.id);
  });
  res.json({ message: 'Trainer updated' });
}));

// DELETE /api/trainers/:id  (admin) - deactivates login and unassigns members
router.delete('/:id', authorize('admin'), asyncHandler(async (req, res) => {
  await withTransaction(async (conn) => {
    const [[t]] = await conn.query('SELECT * FROM trainers WHERE id = ?', [req.params.id]);
    if (!t) throw new HttpError(404, 'Trainer not found');
    await conn.query('UPDATE users SET is_active = 0 WHERE id = ?', [t.user_id]);
    await conn.query('UPDATE members SET trainer_id = NULL WHERE trainer_id = ?', [t.id]);
    await audit(conn, req.user.id, 'delete', 'trainers', t.id);
  });
  res.json({ message: 'Trainer removed' });
}));

module.exports = router;

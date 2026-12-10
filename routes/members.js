// FR-03 Member management + per-member history views.
const router = require('express').Router();
const bcrypt = require('bcryptjs');
const { pool, withTransaction } = require('../config/db');
const { authorize } = require('../middleware/auth');
const {
  asyncHandler, requireFields, HttpError, isValidEmail, isValidDate, audit, notify, assertMemberAccess,
} = require('../utils/helpers');
const { createMembership, recordPayment } = require('../services/membershipService');

const GENDERS = ['male', 'female', 'other'];

// Current membership + amount due for one member.
async function membershipSummary(db, memberId) {
  const [rows] = await db.query(
    `SELECT ms.id, ms.plan_id, p.name AS plan_name, ms.start_date, ms.end_date, ms.status, ms.total_amount,
            COALESCE((SELECT SUM(amount) FROM payments WHERE membership_id = ms.id), 0) AS paid,
            DATEDIFF(ms.end_date, CURDATE()) AS days_left
       FROM memberships ms JOIN membership_plans p ON p.id = ms.plan_id
      WHERE ms.member_id = ? AND ms.status IN ('active','pending','frozen') AND ms.end_date >= CURDATE()
      ORDER BY FIELD(ms.status, 'active', 'frozen', 'pending'), ms.start_date`,
    [memberId]
  );
  const [[due]] = await db.query(
    `SELECT COALESCE(SUM(ms.total_amount - COALESCE((SELECT SUM(amount) FROM payments WHERE membership_id = ms.id), 0)), 0) AS total_due
       FROM memberships ms WHERE ms.member_id = ? AND ms.status <> 'cancelled'`,
    [memberId]
  );
  const current = rows.find((r) => r.status === 'active' || r.status === 'frozen') || null;
  const upcoming = rows.filter((r) => r.status === 'pending');
  let status = 'none';
  if (current) status = current.status;
  else if (upcoming.length) status = 'pending';
  else {
    const [[c]] = await db.query('SELECT COUNT(*) AS n FROM memberships WHERE member_id = ?', [memberId]);
    if (c.n > 0) status = 'expired';
  }
  return { status, current, upcoming, total_due: Math.max(0, Number(due.total_due)) };
}

// GET /api/members?q=&page=&status=active|expired|none   (admin: all, trainer: assigned only)
router.get('/', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  const q = `%${(req.query.q || '').trim()}%`;
  const page = Math.max(1, Number(req.query.page) || 1);
  const limit = Math.min(100, Number(req.query.limit) || 50);
  const params = [q, q, q];
  let where = 'm.is_deleted = 0 AND (u.name LIKE ? OR u.email LIKE ? OR u.phone LIKE ?)';
  if (req.user.role === 'trainer') {
    where += ' AND m.trainer_id = ?';
    params.push(req.user.trainer_id || 0);
  }
  if (req.query.trainer_id) {
    where += ' AND m.trainer_id = ?';
    params.push(Number(req.query.trainer_id));
  }
  const [rows] = await pool.query(
    `SELECT m.id, u.id AS user_id, u.name, u.email, u.phone, m.gender, m.join_date, m.trainer_id, tu.name AS trainer_name,
            cm.plan_name, cm.end_date, cm.status AS current_status,
            (SELECT COUNT(*) FROM memberships x WHERE x.member_id = m.id) AS membership_count,
            (SELECT COUNT(*) FROM memberships x WHERE x.member_id = m.id AND x.status = 'pending') AS pending_count,
            (SELECT COALESCE(SUM(x.total_amount - COALESCE((SELECT SUM(pp.amount) FROM payments pp WHERE pp.membership_id = x.id),0)),0)
               FROM memberships x WHERE x.member_id = m.id AND x.status <> 'cancelled') AS total_due
       FROM members m
       JOIN users u ON u.id = m.user_id
       LEFT JOIN trainers t ON t.id = m.trainer_id
       LEFT JOIN users tu ON tu.id = t.user_id
       LEFT JOIN (
         SELECT ms.member_id, ms.end_date, ms.status, p.name AS plan_name
           FROM memberships ms JOIN membership_plans p ON p.id = ms.plan_id
          WHERE ms.status IN ('active','frozen') AND ms.end_date >= CURDATE()
       ) cm ON cm.member_id = m.id
      WHERE ${where}
      ORDER BY u.name
      LIMIT ? OFFSET ?`,
    [...params, limit, (page - 1) * limit]
  );
  let list = rows.map((r) => ({
    ...r,
    membership_status: r.current_status || (r.pending_count > 0 ? 'pending' : r.membership_count > 0 ? 'expired' : 'none'),
    total_due: Math.max(0, Number(r.total_due)),
  }));
  if (req.query.status) list = list.filter((r) => r.membership_status === req.query.status);
  res.json(list);
}));

// POST /api/members  (admin) - creates login + member profile, optional first membership + payment
router.post('/', authorize('admin'), asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['name', 'email']);
  if (!isValidEmail(b.email)) throw new HttpError(400, 'Invalid email address');
  if (b.gender && !GENDERS.includes(b.gender)) throw new HttpError(400, 'Invalid gender');
  if (b.dob && !isValidDate(b.dob)) throw new HttpError(400, 'Date of birth must be YYYY-MM-DD');
  const password = String(b.password || '').trim() || 'member123';
  if (password.length < 6) throw new HttpError(400, 'Password must be at least 6 characters');

  const result = await withTransaction(async (conn) => {
    const email = String(b.email).trim().toLowerCase();
    const [exists] = await conn.query('SELECT id FROM users WHERE email = ?', [email]);
    if (exists.length) throw new HttpError(409, 'A user with this email already exists');
    const hash = await bcrypt.hash(password, 10);
    const [u] = await conn.query(
      "INSERT INTO users (name, email, phone, password_hash, role) VALUES (?,?,?,?,'member')",
      [String(b.name).trim(), email, b.phone || null, hash]
    );
    const [m] = await conn.query(
      `INSERT INTO members (user_id, trainer_id, gender, dob, address, emergency_contact, join_date)
       VALUES (?,?,?,?,?,?,CURDATE())`,
      [u.insertId, b.trainer_id || null, b.gender || null, b.dob || null, b.address || null, b.emergency_contact || null]
    );
    await audit(conn, req.user.id, 'create', 'members', m.insertId, email);
    await notify(conn, u.insertId, 'Welcome!', `Welcome to the gym, ${b.name}. Your account is ready.`, 'info');

    let membership = null;
    let payment = null;
    if (b.plan_id) {
      membership = await createMembership(conn, { memberId: m.insertId, planId: b.plan_id, discount: b.discount, userId: req.user.id });
      if (b.payment_amount && Number(b.payment_amount) > 0) {
        payment = await recordPayment(conn, {
          membershipId: membership.id, amount: b.payment_amount, method: b.payment_method || 'cash', userId: req.user.id,
        });
      }
    }
    return { id: m.insertId, user_id: u.insertId, membership, payment, default_password: b.password ? undefined : password };
  });
  res.status(201).json(result);
}));

// GET /api/members/:id  (admin, assigned trainer, or the member themself)
router.get('/:id', asyncHandler(async (req, res) => {
  await assertMemberAccess(req, req.params.id);
  const [[m]] = await pool.query(
    `SELECT m.id, u.id AS user_id, u.name, u.email, u.phone, u.is_active, m.gender, m.dob, m.address, m.emergency_contact,
            m.join_date, m.trainer_id, tu.name AS trainer_name, tu.phone AS trainer_phone
       FROM members m JOIN users u ON u.id = m.user_id
       LEFT JOIN trainers t ON t.id = m.trainer_id LEFT JOIN users tu ON tu.id = t.user_id
      WHERE m.id = ?`,
    [req.params.id]
  );
  const summary = await membershipSummary(pool, req.params.id);
  const [[att]] = await pool.query(
    `SELECT COUNT(*) AS visits_this_month,
            (SELECT COUNT(*) FROM attendance WHERE member_id = ? AND check_out IS NULL AND DATE(check_in) = CURDATE()) AS checked_in_now
       FROM attendance WHERE member_id = ? AND check_in >= DATE_FORMAT(CURDATE(), '%Y-%m-01')`,
    [req.params.id, req.params.id]
  );
  res.json({ ...m, membership: summary, attendance: att });
}));

// PUT /api/members/:id  (admin)
router.put('/:id', authorize('admin'), asyncHandler(async (req, res) => {
  const b = req.body;
  const m = await assertMemberAccess(req, req.params.id);
  requireFields(b, ['name', 'email']);
  if (!isValidEmail(b.email)) throw new HttpError(400, 'Invalid email address');
  if (b.gender && !GENDERS.includes(b.gender)) throw new HttpError(400, 'Invalid gender');
  if (b.dob && !isValidDate(b.dob)) throw new HttpError(400, 'Date of birth must be YYYY-MM-DD');
  await withTransaction(async (conn) => {
    const email = String(b.email).trim().toLowerCase();
    const [dup] = await conn.query('SELECT id FROM users WHERE email = ? AND id <> ?', [email, m.user_id]);
    if (dup.length) throw new HttpError(409, 'Another user already uses this email');
    await conn.query('UPDATE users SET name = ?, email = ?, phone = ? WHERE id = ?', [String(b.name).trim(), email, b.phone || null, m.user_id]);
    await conn.query(
      'UPDATE members SET gender = ?, dob = ?, address = ?, emergency_contact = ? WHERE id = ?',
      [b.gender || null, b.dob || null, b.address || null, b.emergency_contact || null, m.id]
    );
    if (b.password) {
      if (String(b.password).length < 6) throw new HttpError(400, 'Password must be at least 6 characters');
      await conn.query('UPDATE users SET password_hash = ? WHERE id = ?', [await bcrypt.hash(String(b.password), 10), m.user_id]);
    }
    await audit(conn, req.user.id, 'update', 'members', m.id);
  });
  res.json({ message: 'Member updated' });
}));

// DELETE /api/members/:id  (admin) - soft delete so payment history is kept
router.delete('/:id', authorize('admin'), asyncHandler(async (req, res) => {
  const m = await assertMemberAccess(req, req.params.id);
  await withTransaction(async (conn) => {
    await conn.query('UPDATE members SET is_deleted = 1 WHERE id = ?', [m.id]);
    await conn.query('UPDATE users SET is_active = 0 WHERE id = ?', [m.user_id]);
    await conn.query("UPDATE memberships SET status = 'cancelled' WHERE member_id = ? AND status IN ('pending')", [m.id]);
    await audit(conn, req.user.id, 'delete', 'members', m.id);
  });
  res.json({ message: 'Member removed' });
}));

// PUT /api/members/:id/trainer { trainer_id | null }  (admin)
router.put('/:id/trainer', authorize('admin'), asyncHandler(async (req, res) => {
  const m = await assertMemberAccess(req, req.params.id);
  const trainerId = req.body.trainer_id ? Number(req.body.trainer_id) : null;
  let trainerUserId = null;
  if (trainerId) {
    const [[t]] = await pool.query(
      'SELECT t.id, t.user_id, u.name FROM trainers t JOIN users u ON u.id = t.user_id WHERE t.id = ? AND u.is_active = 1',
      [trainerId]
    );
    if (!t) throw new HttpError(404, 'Trainer not found');
    trainerUserId = t.user_id;
    await notify(pool, m.user_id, 'Trainer assigned', `${t.name} is now your trainer.`, 'info');
  }
  await pool.query('UPDATE members SET trainer_id = ? WHERE id = ?', [trainerId, m.id]);
  const [[mu]] = await pool.query('SELECT name FROM users WHERE id = ?', [m.user_id]);
  if (trainerUserId) await notify(pool, trainerUserId, 'New member assigned', `${mu.name} has been assigned to you.`, 'info');
  await audit(pool, req.user.id, 'assign_trainer', 'members', m.id, `trainer ${trainerId}`);
  res.json({ message: 'Trainer updated' });
}));

// ---------- Per-member history (access-checked) ----------

// GET /api/members/:id/memberships
router.get('/:id/memberships', asyncHandler(async (req, res) => {
  await assertMemberAccess(req, req.params.id);
  const [rows] = await pool.query(
    `SELECT ms.*, p.name AS plan_name, p.duration_days,
            COALESCE((SELECT SUM(amount) FROM payments WHERE membership_id = ms.id), 0) AS paid
       FROM memberships ms JOIN membership_plans p ON p.id = ms.plan_id
      WHERE ms.member_id = ? ORDER BY ms.start_date DESC`,
    [req.params.id]
  );
  res.json(rows.map((r) => ({ ...r, due: Math.max(0, Math.round((r.total_amount - r.paid) * 100) / 100) })));
}));

// GET /api/members/:id/payments
router.get('/:id/payments', asyncHandler(async (req, res) => {
  await assertMemberAccess(req, req.params.id);
  if (req.user.role === 'trainer') throw new HttpError(403, 'Trainers cannot view payments');
  const [rows] = await pool.query(
    `SELECT pay.*, p.name AS plan_name, ru.name AS received_by_name
       FROM payments pay
       JOIN memberships ms ON ms.id = pay.membership_id
       JOIN membership_plans p ON p.id = ms.plan_id
       LEFT JOIN users ru ON ru.id = pay.received_by
      WHERE ms.member_id = ? ORDER BY pay.paid_at DESC`,
    [req.params.id]
  );
  res.json(rows);
}));

// GET /api/members/:id/attendance?limit=
router.get('/:id/attendance', asyncHandler(async (req, res) => {
  await assertMemberAccess(req, req.params.id);
  const limit = Math.min(365, Number(req.query.limit) || 60);
  const [rows] = await pool.query(
    `SELECT id, check_in, check_out, TIMESTAMPDIFF(MINUTE, check_in, check_out) AS minutes
       FROM attendance WHERE member_id = ? ORDER BY check_in DESC LIMIT ?`,
    [req.params.id, limit]
  );
  res.json(rows);
}));

// GET /api/members/:id/workouts  - plans with their exercises
router.get('/:id/workouts', asyncHandler(async (req, res) => {
  await assertMemberAccess(req, req.params.id);
  const [plans] = await pool.query(
    `SELECT wp.*, tu.name AS trainer_name FROM workout_plans wp
       LEFT JOIN trainers t ON t.id = wp.trainer_id LEFT JOIN users tu ON tu.id = t.user_id
      WHERE wp.member_id = ? ORDER BY wp.created_at DESC`,
    [req.params.id]
  );
  if (plans.length) {
    const [ex] = await pool.query(
      `SELECT we.*, e.name AS exercise_name, e.muscle_group, e.instructions FROM workout_exercises we
         JOIN exercises e ON e.id = we.exercise_id
        WHERE we.plan_id IN (?) ORDER BY we.day_of_week, we.id`,
      [plans.map((p) => p.id)]
    );
    plans.forEach((p) => { p.exercises = ex.filter((e) => e.plan_id === p.id); });
  }
  res.json(plans);
}));

// GET /api/members/:id/progress
router.get('/:id/progress', asyncHandler(async (req, res) => {
  await assertMemberAccess(req, req.params.id);
  const [rows] = await pool.query(
    `SELECT pr.*, tu.name AS trainer_name FROM progress_records pr
       LEFT JOIN trainers t ON t.id = pr.trainer_id LEFT JOIN users tu ON tu.id = t.user_id
      WHERE pr.member_id = ? ORDER BY pr.record_date DESC, pr.id DESC`,
    [req.params.id]
  );
  res.json(rows);
}));

module.exports = router;
module.exports.membershipSummary = membershipSummary;

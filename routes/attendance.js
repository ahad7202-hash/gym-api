// FR-08 Attendance: daily check-in / check-out.
const router = require('express').Router();
const { pool, withTransaction } = require('../config/db');
const { authorize } = require('../middleware/auth');
const { asyncHandler, HttpError, isValidDate, assertMemberAccess } = require('../utils/helpers');

// Admin checks anyone in; a member may check themself in.
function resolveMemberId(req) {
  if (req.user.role === 'member') return req.user.member_id;
  if (req.user.role === 'admin') {
    if (!req.body.member_id) throw new HttpError(400, 'member_id is required');
    return Number(req.body.member_id);
  }
  throw new HttpError(403, 'Trainers cannot check members in or out');
}

// POST /api/attendance/check-in { member_id }
router.post('/check-in', asyncHandler(async (req, res) => {
  const memberId = resolveMemberId(req);
  const record = await withTransaction(async (conn) => {
    await assertMemberAccess(req, memberId, conn);
    await conn.query('SELECT id FROM members WHERE id = ? FOR UPDATE', [memberId]);
    // BR-8: only a currently active, non-expired membership allows entry.
    const [active] = await conn.query(
      `SELECT id FROM memberships
        WHERE member_id = ? AND status = 'active' AND start_date <= CURDATE() AND end_date >= CURDATE() LIMIT 1`,
      [memberId]
    );
    if (!active.length) throw new HttpError(403, 'No active membership. Please renew before checking in.');
    const [open] = await conn.query(
      'SELECT id FROM attendance WHERE member_id = ? AND check_out IS NULL AND DATE(check_in) = CURDATE()',
      [memberId]
    );
    if (open.length) throw new HttpError(409, 'Already checked in. Please check out first.');
    const [r] = await conn.query('INSERT INTO attendance (member_id, check_in) VALUES (?, NOW())', [memberId]);
    const [[row]] = await conn.query('SELECT * FROM attendance WHERE id = ?', [r.insertId]);
    return row;
  });
  res.status(201).json(record);
}));

// POST /api/attendance/check-out { member_id }
router.post('/check-out', asyncHandler(async (req, res) => {
  const memberId = resolveMemberId(req);
  await assertMemberAccess(req, memberId);
  const [open] = await pool.query(
    'SELECT id FROM attendance WHERE member_id = ? AND check_out IS NULL ORDER BY check_in DESC LIMIT 1',
    [memberId]
  );
  if (!open.length) throw new HttpError(409, 'This member is not checked in');
  await pool.query('UPDATE attendance SET check_out = NOW() WHERE id = ?', [open[0].id]);
  const [[row]] = await pool.query(
    'SELECT *, TIMESTAMPDIFF(MINUTE, check_in, check_out) AS minutes FROM attendance WHERE id = ?',
    [open[0].id]
  );
  res.json(row);
}));

// GET /api/attendance?date=YYYY-MM-DD  (admin: everyone; trainer: assigned members)
router.get('/', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  const date = req.query.date || null;
  if (date && !isValidDate(date)) throw new HttpError(400, 'date must be YYYY-MM-DD');
  const params = [date];
  let extra = '';
  if (req.user.role === 'trainer') {
    extra = ' AND m.trainer_id = ?';
    params.push(req.user.trainer_id || 0);
  }
  const [rows] = await pool.query(
    `SELECT a.id, a.member_id, u.name, u.phone, a.check_in, a.check_out,
            TIMESTAMPDIFF(MINUTE, a.check_in, COALESCE(a.check_out, NOW())) AS minutes
       FROM attendance a
       JOIN members m ON m.id = a.member_id
       JOIN users u ON u.id = m.user_id
      WHERE DATE(a.check_in) = COALESCE(?, CURDATE()) ${extra}
      ORDER BY a.check_in DESC`,
    params
  );
  res.json(rows);
}));

module.exports = router;

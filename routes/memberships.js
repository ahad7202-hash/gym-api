// FR-05/FR-06 Membership management + expiry handling.
const router = require('express').Router();
const { pool, withTransaction } = require('../config/db');
const { authorize } = require('../middleware/auth');
const { asyncHandler, requireFields, HttpError, isValidDate, audit, notify } = require('../utils/helpers');
const { createMembership, recordPayment } = require('../services/membershipService');

// POST /api/memberships  (admin)
// { member_id, plan_id, start_date?, discount?, renew?, payment_amount?, payment_method? }
router.post('/', authorize('admin'), asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['member_id', 'plan_id']);
  if (b.start_date && !isValidDate(b.start_date)) throw new HttpError(400, 'start_date must be YYYY-MM-DD');
  const result = await withTransaction(async (conn) => {
    const membership = await createMembership(conn, {
      memberId: Number(b.member_id),
      planId: Number(b.plan_id),
      startDate: b.start_date,
      discount: b.discount,
      renew: !!b.renew,
      userId: req.user.id,
    });
    let payment = null;
    if (b.payment_amount && Number(b.payment_amount) > 0) {
      payment = await recordPayment(conn, {
        membershipId: membership.id, amount: b.payment_amount, method: b.payment_method || 'cash', userId: req.user.id,
      });
    }
    return { membership, payment };
  });
  res.status(201).json(result);
}));

async function loadMembership(conn, id) {
  const [rows] = await conn.query(
    'SELECT ms.*, m.user_id AS member_user_id FROM memberships ms JOIN members m ON m.id = ms.member_id WHERE ms.id = ? FOR UPDATE',
    [id]
  );
  if (!rows.length) throw new HttpError(404, 'Membership not found');
  return rows[0];
}

// PUT /api/memberships/:id/freeze  (admin) - pause; frozen memberships do not allow check-in
router.put('/:id/freeze', authorize('admin'), asyncHandler(async (req, res) => {
  await withTransaction(async (conn) => {
    const ms = await loadMembership(conn, req.params.id);
    if (ms.status !== 'active') throw new HttpError(400, 'Only an active membership can be frozen');
    await conn.query("UPDATE memberships SET status = 'frozen', frozen_at = CURDATE() WHERE id = ?", [ms.id]);
    await audit(conn, req.user.id, 'freeze', 'memberships', ms.id);
    await notify(conn, ms.member_user_id, 'Membership frozen', 'Your membership has been paused.', 'membership');
  });
  res.json({ message: 'Membership frozen' });
}));

// PUT /api/memberships/:id/unfreeze  (admin) - resumes and extends end date by the days frozen
router.put('/:id/unfreeze', authorize('admin'), asyncHandler(async (req, res) => {
  const out = await withTransaction(async (conn) => {
    const ms = await loadMembership(conn, req.params.id);
    if (ms.status !== 'frozen') throw new HttpError(400, 'Membership is not frozen');
    const [[f]] = await conn.query('SELECT GREATEST(DATEDIFF(CURDATE(), ?), 0) AS days', [ms.frozen_at]);
    const days = Number(f.days);
    await conn.query(
      "UPDATE memberships SET end_date = DATE_ADD(end_date, INTERVAL ? DAY), status = 'active', frozen_at = NULL WHERE id = ?",
      [days, ms.id]
    );
    // Push any queued (pending) renewals back by the same number of days.
    await conn.query(
      `UPDATE memberships SET start_date = DATE_ADD(start_date, INTERVAL ? DAY), end_date = DATE_ADD(end_date, INTERVAL ? DAY)
        WHERE member_id = ? AND status = 'pending'`,
      [days, days, ms.member_id]
    );
    const [[n]] = await conn.query('SELECT end_date FROM memberships WHERE id = ?', [ms.id]);
    await audit(conn, req.user.id, 'unfreeze', 'memberships', ms.id, `new end ${n.end_date}`);
    await notify(conn, ms.member_user_id, 'Membership resumed', `Your membership is active again until ${n.end_date}.`, 'membership');
    return n;
  });
  res.json({ message: 'Membership resumed', end_date: out.end_date });
}));

// PUT /api/memberships/:id/cancel  (admin)
router.put('/:id/cancel', authorize('admin'), asyncHandler(async (req, res) => {
  await withTransaction(async (conn) => {
    const ms = await loadMembership(conn, req.params.id);
    if (['cancelled', 'expired'].includes(ms.status)) throw new HttpError(400, `Membership is already ${ms.status}`);
    await conn.query("UPDATE memberships SET status = 'cancelled' WHERE id = ?", [ms.id]);
    await audit(conn, req.user.id, 'cancel', 'memberships', ms.id, req.body.reason || null);
    await notify(conn, ms.member_user_id, 'Membership cancelled', 'Your membership has been cancelled.', 'membership');
  });
  res.json({ message: 'Membership cancelled' });
}));

// GET /api/memberships/expiring?days=7  (admin)
router.get('/expiring', authorize('admin'), asyncHandler(async (req, res) => {
  const days = Math.min(60, Number(req.query.days) || 7);
  const [rows] = await pool.query(
    `SELECT ms.id, ms.member_id, u.name, u.phone, p.name AS plan_name, ms.end_date, DATEDIFF(ms.end_date, CURDATE()) AS days_left
       FROM memberships ms
       JOIN members m ON m.id = ms.member_id AND m.is_deleted = 0
       JOIN users u ON u.id = m.user_id
       JOIN membership_plans p ON p.id = ms.plan_id
      WHERE ms.status = 'active' AND ms.end_date BETWEEN CURDATE() AND DATE_ADD(CURDATE(), INTERVAL ? DAY)
        AND NOT EXISTS (SELECT 1 FROM memberships n WHERE n.member_id = ms.member_id AND n.status = 'pending')
      ORDER BY ms.end_date`,
    [days]
  );
  res.json(rows);
}));

module.exports = router;

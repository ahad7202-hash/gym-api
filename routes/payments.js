// FR-07 Payment management.
const router = require('express').Router();
const { pool, withTransaction } = require('../config/db');
const { authorize } = require('../middleware/auth');
const { asyncHandler, requireFields, HttpError, isValidDate } = require('../utils/helpers');
const { recordPayment } = require('../services/membershipService');

router.use(authorize('admin'));

// POST /api/payments { membership_id, amount, method, note }
router.post('/', asyncHandler(async (req, res) => {
  requireFields(req.body, ['membership_id', 'amount']);
  const payment = await withTransaction((conn) =>
    recordPayment(conn, {
      membershipId: Number(req.body.membership_id),
      amount: req.body.amount,
      method: req.body.method || 'cash',
      note: req.body.note || null,
      userId: req.user.id,
    })
  );
  res.status(201).json(payment);
}));

// GET /api/payments?from=YYYY-MM-DD&to=YYYY-MM-DD&limit=
router.get('/', asyncHandler(async (req, res) => {
  const params = [];
  let where = '1=1';
  if (req.query.from) {
    if (!isValidDate(req.query.from)) throw new HttpError(400, 'from must be YYYY-MM-DD');
    where += ' AND pay.paid_at >= ?';
    params.push(req.query.from);
  }
  if (req.query.to) {
    if (!isValidDate(req.query.to)) throw new HttpError(400, 'to must be YYYY-MM-DD');
    where += ' AND pay.paid_at < DATE_ADD(?, INTERVAL 1 DAY)';
    params.push(req.query.to);
  }
  const limit = Math.min(500, Number(req.query.limit) || 100);
  const [rows] = await pool.query(
    `SELECT pay.*, u.name AS member_name, ms.member_id, p.name AS plan_name
       FROM payments pay
       JOIN memberships ms ON ms.id = pay.membership_id
       JOIN members m ON m.id = ms.member_id
       JOIN users u ON u.id = m.user_id
       JOIN membership_plans p ON p.id = ms.plan_id
      WHERE ${where}
      ORDER BY pay.paid_at DESC LIMIT ?`,
    [...params, limit]
  );
  res.json(rows);
}));

// GET /api/payments/due - memberships with money still owed
router.get('/due', asyncHandler(async (req, res) => {
  const [rows] = await pool.query(
    `SELECT * FROM (
       SELECT ms.id AS membership_id, ms.member_id, u.name, u.phone, p.name AS plan_name, ms.start_date, ms.end_date, ms.status,
              ms.total_amount,
              COALESCE((SELECT SUM(amount) FROM payments WHERE membership_id = ms.id), 0) AS paid
         FROM memberships ms
         JOIN members m ON m.id = ms.member_id AND m.is_deleted = 0
         JOIN users u ON u.id = m.user_id
         JOIN membership_plans p ON p.id = ms.plan_id
        WHERE ms.status IN ('active','pending','frozen','expired')
     ) x
     WHERE x.total_amount - x.paid > 0
     ORDER BY x.end_date`
  );
  res.json(rows.map((r) => ({ ...r, due: Math.round((r.total_amount - r.paid) * 100) / 100 })));
}));

module.exports = router;

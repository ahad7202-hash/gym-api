// FR-05 Membership plans.
const router = require('express').Router();
const { pool } = require('../config/db');
const { authorize } = require('../middleware/auth');
const { asyncHandler, requireFields, HttpError, toNumber, audit } = require('../utils/helpers');

// GET /api/plans?all=1  (everyone sees active plans; admin can include inactive)
router.get('/', asyncHandler(async (req, res) => {
  const all = req.user.role === 'admin' && req.query.all === '1';
  const [rows] = await pool.query(
    `SELECT p.*, (SELECT COUNT(*) FROM memberships ms WHERE ms.plan_id = p.id AND ms.status = 'active' AND ms.end_date >= CURDATE()) AS active_members
       FROM membership_plans p ${all ? '' : 'WHERE p.is_active = 1'} ORDER BY p.duration_days`
  );
  res.json(rows);
}));

function readPlan(b) {
  requireFields(b, ['name', 'duration_days', 'price']);
  const duration = toNumber(b.duration_days, 'duration_days', { min: 1 });
  if (!Number.isInteger(duration)) throw new HttpError(400, 'duration_days must be a whole number');
  return [String(b.name).trim(), duration, toNumber(b.price, 'price', { min: 0 }), b.description || null];
}

router.post('/', authorize('admin'), asyncHandler(async (req, res) => {
  const values = readPlan(req.body);
  const [r] = await pool.query('INSERT INTO membership_plans (name, duration_days, price, description) VALUES (?,?,?,?)', values);
  await audit(pool, req.user.id, 'create', 'membership_plans', r.insertId, values[0]);
  res.status(201).json({ id: r.insertId });
}));

// Editing a plan does not change memberships already sold (they store their own dates/amount).
router.put('/:id', authorize('admin'), asyncHandler(async (req, res) => {
  const values = readPlan(req.body);
  const isActive = req.body.is_active === undefined ? 1 : (req.body.is_active ? 1 : 0);
  const [r] = await pool.query(
    'UPDATE membership_plans SET name = ?, duration_days = ?, price = ?, description = ?, is_active = ? WHERE id = ?',
    [...values, isActive, req.params.id]
  );
  if (!r.affectedRows) throw new HttpError(404, 'Plan not found');
  await audit(pool, req.user.id, 'update', 'membership_plans', Number(req.params.id));
  res.json({ message: 'Plan updated' });
}));

// DELETE = deactivate (plans are referenced by old memberships)
router.delete('/:id', authorize('admin'), asyncHandler(async (req, res) => {
  await pool.query('UPDATE membership_plans SET is_active = 0 WHERE id = ?', [req.params.id]);
  await audit(pool, req.user.id, 'deactivate', 'membership_plans', Number(req.params.id));
  res.json({ message: 'Plan deactivated' });
}));

module.exports = router;

// FR-11 Reports and analytics (admin).
const router = require('express').Router();
const { pool } = require('../config/db');
const { authorize } = require('../middleware/auth');
const { asyncHandler, HttpError } = require('../utils/helpers');

router.use(authorize('admin'));

// GET /api/reports/dashboard
router.get('/dashboard', asyncHandler(async (req, res) => {
  const [[counts]] = await pool.query(
    `SELECT
       (SELECT COUNT(*) FROM members WHERE is_deleted = 0) AS total_members,
       (SELECT COUNT(DISTINCT ms.member_id) FROM memberships ms JOIN members m ON m.id = ms.member_id AND m.is_deleted = 0
         WHERE ms.status = 'active' AND ms.start_date <= CURDATE() AND ms.end_date >= CURDATE()) AS active_memberships,
       (SELECT COUNT(*) FROM trainers t JOIN users u ON u.id = t.user_id WHERE u.is_active = 1) AS total_trainers,
       (SELECT COALESCE(SUM(amount),0) FROM payments WHERE paid_at >= DATE_FORMAT(CURDATE(), '%Y-%m-01')) AS revenue_this_month,
       (SELECT COALESCE(SUM(amount),0) FROM expenses WHERE expense_date >= DATE_FORMAT(CURDATE(), '%Y-%m-01')) AS expenses_this_month,
       (SELECT COUNT(*) FROM attendance WHERE DATE(check_in) = CURDATE()) AS checkins_today,
       (SELECT COUNT(*) FROM attendance WHERE DATE(check_in) = CURDATE() AND check_out IS NULL) AS in_gym_now,
       (SELECT COUNT(*) FROM memberships WHERE status = 'active' AND end_date BETWEEN CURDATE() AND DATE_ADD(CURDATE(), INTERVAL 7 DAY)) AS expiring_7_days`
  );
  const [[due]] = await pool.query(
    `SELECT COALESCE(SUM(GREATEST(ms.total_amount - COALESCE((SELECT SUM(amount) FROM payments WHERE membership_id = ms.id), 0), 0)), 0) AS total_due
       FROM memberships ms JOIN members m ON m.id = ms.member_id AND m.is_deleted = 0
      WHERE ms.status <> 'cancelled'`
  );
  const [revenue] = await pool.query(
    `SELECT DATE_FORMAT(paid_at, '%Y-%m') AS month, SUM(amount) AS total
       FROM payments WHERE paid_at >= DATE_SUB(DATE_FORMAT(CURDATE(), '%Y-%m-01'), INTERVAL 5 MONTH)
      GROUP BY DATE_FORMAT(paid_at, '%Y-%m') ORDER BY month`
  );
  const [expiring] = await pool.query(
    `SELECT ms.member_id, u.name, p.name AS plan_name, ms.end_date, DATEDIFF(ms.end_date, CURDATE()) AS days_left
       FROM memberships ms JOIN members m ON m.id = ms.member_id AND m.is_deleted = 0
       JOIN users u ON u.id = m.user_id JOIN membership_plans p ON p.id = ms.plan_id
      WHERE ms.status = 'active' AND ms.end_date BETWEEN CURDATE() AND DATE_ADD(CURDATE(), INTERVAL 7 DAY)
      ORDER BY ms.end_date LIMIT 10`
  );
  // Fill the last 6 months so the chart always has 6 bars.
  const months = [];
  const now = new Date();
  for (let i = 5; i >= 0; i--) {
    const d = new Date(now.getFullYear(), now.getMonth() - i, 1);
    const key = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`;
    const found = revenue.find((r) => r.month === key);
    months.push({ month: key, total: found ? Number(found.total) : 0 });
  }
  res.json({ ...counts, total_due: Number(due.total_due), revenue_by_month: months, expiring_soon: expiring });
}));

// GET /api/reports/monthly?month=YYYY-MM
router.get('/monthly', asyncHandler(async (req, res) => {
  const month = req.query.month || new Date().toISOString().slice(0, 7);
  if (!/^\d{4}-\d{2}$/.test(month)) throw new HttpError(400, 'month must be YYYY-MM');
  const start = `${month}-01`;
  const range = [start, start];
  const RANGE = '>= ? AND {col} < DATE_ADD(?, INTERVAL 1 MONTH)';
  const r = (col) => `${col} ${RANGE.replace('{col}', col)}`;

  const [[income]] = await pool.query(`SELECT COALESCE(SUM(amount),0) AS total, COUNT(*) AS count FROM payments WHERE ${r('paid_at')}`, range);
  const [byMethod] = await pool.query(
    `SELECT method, SUM(amount) AS total, COUNT(*) AS count FROM payments WHERE ${r('paid_at')} GROUP BY method ORDER BY total DESC`, range
  );
  const [[expense]] = await pool.query(`SELECT COALESCE(SUM(amount),0) AS total FROM expenses WHERE ${r('expense_date')}`, range);
  const [byCategory] = await pool.query(
    `SELECT category, SUM(amount) AS total FROM expenses WHERE ${r('expense_date')} GROUP BY category ORDER BY total DESC`, range
  );
  const [[att]] = await pool.query(
    `SELECT COUNT(*) AS visits, COUNT(DISTINCT member_id) AS unique_members,
            ROUND(AVG(TIMESTAMPDIFF(MINUTE, check_in, check_out))) AS avg_minutes
       FROM attendance WHERE ${r('check_in')}`, range
  );
  const [daily] = await pool.query(
    `SELECT DATE(check_in) AS day, COUNT(*) AS visits FROM attendance WHERE ${r('check_in')} GROUP BY DATE(check_in) ORDER BY day`, range
  );
  const [[ms]] = await pool.query(
    `SELECT COUNT(*) AS new_memberships, COALESCE(SUM(total_amount),0) AS value
       FROM memberships WHERE ${r('created_at')} AND status <> 'cancelled'`, range
  );
  const [byPlan] = await pool.query(
    `SELECT p.name AS plan_name, COUNT(*) AS count FROM memberships ms JOIN membership_plans p ON p.id = ms.plan_id
      WHERE ${r('ms.created_at')} AND ms.status <> 'cancelled' GROUP BY p.id, p.name ORDER BY count DESC`, range
  );
  const [[expired]] = await pool.query(`SELECT COUNT(*) AS n FROM memberships WHERE ${r('end_date')} AND end_date < CURDATE()`, range);
  const [[newMembers]] = await pool.query(`SELECT COUNT(*) AS n FROM members WHERE ${r('join_date')}`, range);

  res.json({
    month,
    income: { total: Number(income.total), count: income.count, by_method: byMethod },
    expenses: { total: Number(expense.total), by_category: byCategory },
    profit: Math.round((income.total - expense.total) * 100) / 100,
    attendance: { ...att, daily },
    memberships: { new: ms.new_memberships, value: Number(ms.value), expired: expired.n, by_plan: byPlan, new_members: newMembers.n },
  });
}));

module.exports = router;

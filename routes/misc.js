// Expenses (FR-13) and notifications (FR-10).
const express = require('express');
const { pool } = require('../config/db');
const { authorize } = require('../middleware/auth');
const { asyncHandler, requireFields, HttpError, toNumber, isValidDate, audit, notify } = require('../utils/helpers');

// ---------------- /api/expenses (admin) ----------------
const expenses = express.Router();
expenses.use(authorize('admin'));
const EXPENSE_CATEGORIES = ['rent', 'salary', 'equipment', 'utilities', 'maintenance', 'marketing', 'other'];

// GET /api/expenses?month=YYYY-MM
expenses.get('/', asyncHandler(async (req, res) => {
  const month = req.query.month;
  if (month && !/^\d{4}-\d{2}$/.test(month)) throw new HttpError(400, 'month must be YYYY-MM');
  const [rows] = await pool.query(
    `SELECT e.*, u.name AS created_by_name FROM expenses e LEFT JOIN users u ON u.id = e.created_by
      ${month ? "WHERE DATE_FORMAT(e.expense_date, '%Y-%m') = ?" : ''}
      ORDER BY e.expense_date DESC, e.id DESC LIMIT 300`,
    month ? [month] : []
  );
  res.json(rows);
}));

expenses.get('/categories', (req, res) => res.json(EXPENSE_CATEGORIES));

expenses.post('/', asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['category', 'amount']);
  if (!EXPENSE_CATEGORIES.includes(b.category)) throw new HttpError(400, `Category must be one of: ${EXPENSE_CATEGORIES.join(', ')}`);
  if (b.expense_date && !isValidDate(b.expense_date)) throw new HttpError(400, 'expense_date must be YYYY-MM-DD');
  const amount = toNumber(b.amount, 'amount', { min: 0.01 });
  const [r] = await pool.query(
    'INSERT INTO expenses (category, amount, expense_date, note, created_by) VALUES (?,?,COALESCE(?, CURDATE()),?,?)',
    [b.category, amount, b.expense_date || null, b.note || null, req.user.id]
  );
  await audit(pool, req.user.id, 'create', 'expenses', r.insertId, `${b.category} ${amount}`);
  res.status(201).json({ id: r.insertId });
}));

expenses.delete('/:id', asyncHandler(async (req, res) => {
  await pool.query('DELETE FROM expenses WHERE id = ?', [req.params.id]);
  await audit(pool, req.user.id, 'delete', 'expenses', Number(req.params.id));
  res.json({ message: 'Expense deleted' });
}));

// ---------------- /api/notifications ----------------
const notifications = express.Router();

notifications.get('/', asyncHandler(async (req, res) => {
  const [rows] = await pool.query(
    'SELECT * FROM notifications WHERE user_id = ? ORDER BY created_at DESC, id DESC LIMIT 100',
    [req.user.id]
  );
  const [[c]] = await pool.query('SELECT COUNT(*) AS unread FROM notifications WHERE user_id = ? AND is_read = 0', [req.user.id]);
  res.json({ unread: c.unread, items: rows });
}));

notifications.put('/read-all', asyncHandler(async (req, res) => {
  await pool.query('UPDATE notifications SET is_read = 1 WHERE user_id = ?', [req.user.id]);
  res.json({ message: 'All marked as read' });
}));

notifications.put('/:id/read', asyncHandler(async (req, res) => {
  await pool.query('UPDATE notifications SET is_read = 1 WHERE id = ? AND user_id = ?', [req.params.id, req.user.id]);
  res.json({ message: 'Marked as read' });
}));

// POST /api/notifications/announce { title, message, audience: 'all'|'members'|'trainers' }
// Admin: any audience. Trainer: only their assigned members.
notifications.post('/announce', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['title', 'message']);
  let sql;
  let params = [];
  if (req.user.role === 'trainer') {
    sql = 'SELECT m.user_id AS id FROM members m WHERE m.trainer_id = ? AND m.is_deleted = 0';
    params = [req.user.trainer_id || 0];
  } else if (b.audience === 'members') {
    sql = "SELECT id FROM users WHERE role = 'member' AND is_active = 1";
  } else if (b.audience === 'trainers') {
    sql = "SELECT id FROM users WHERE role = 'trainer' AND is_active = 1";
  } else {
    sql = "SELECT id FROM users WHERE is_active = 1 AND id <> ?";
    params = [req.user.id];
  }
  const [users] = await pool.query(sql, params);
  for (const u of users) await notify(pool, u.id, String(b.title).trim(), String(b.message).trim(), 'announcement');
  await audit(pool, req.user.id, 'announce', 'notifications', null, `${b.title} -> ${users.length}`);
  res.status(201).json({ sent_to: users.length });
}));

module.exports = { expenses, notifications };

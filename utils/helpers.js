const { pool } = require('../config/db');

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

// Wrap async route handlers so errors reach the error handler.
const asyncHandler = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

// Throw 400 if any field is missing/empty.
function requireFields(body, fields) {
  const missing = fields.filter((f) => body[f] === undefined || body[f] === null || String(body[f]).trim() === '');
  if (missing.length) throw new HttpError(400, `Missing required field(s): ${missing.join(', ')}`);
}

function toNumber(value, field, { min = null, allowEmpty = false } = {}) {
  if ((value === undefined || value === null || value === '') && allowEmpty) return null;
  const n = Number(value);
  if (!Number.isFinite(n)) throw new HttpError(400, `${field} must be a number`);
  if (min !== null && n < min) throw new HttpError(400, `${field} must be at least ${min}`);
  return n;
}

function isValidEmail(email) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(String(email || ''));
}

function isValidDate(d) {
  return /^\d{4}-\d{2}-\d{2}$/.test(String(d || ''));
}

// Write an audit log entry (FR-14). `db` may be the pool or a transaction connection.
async function audit(db, userId, action, tableName, recordId, details = null) {
  await (db || pool).query(
    'INSERT INTO audit_logs (user_id, action, table_name, record_id, details) VALUES (?,?,?,?,?)',
    [userId || null, action, tableName, recordId || null, details ? String(details).slice(0, 500) : null]
  );
}

// Create a notification for one user (FR-10).
async function notify(db, userId, title, message, type = 'info') {
  if (!userId) return;
  await (db || pool).query('INSERT INTO notifications (user_id, title, message, type) VALUES (?,?,?,?)', [
    userId, title, message, type,
  ]);
}

// Check that the logged-in user may see/act on this member (BR-7).
// Admin: any member. Trainer: only assigned members. Member: only themselves.
async function assertMemberAccess(req, memberId, db = pool) {
  const id = Number(memberId);
  const [rows] = await db.query('SELECT id, user_id, trainer_id FROM members WHERE id = ? AND is_deleted = 0', [id]);
  if (!rows.length) throw new HttpError(404, 'Member not found');
  const m = rows[0];
  const u = req.user;
  if (u.role === 'admin') return m;
  if (u.role === 'trainer' && u.trainer_id && m.trainer_id === u.trainer_id) return m;
  if (u.role === 'member' && u.member_id === m.id) return m;
  throw new HttpError(403, 'You do not have access to this member');
}

module.exports = { HttpError, asyncHandler, requireFields, toNumber, isValidEmail, isValidDate, audit, notify, assertMemberAccess };

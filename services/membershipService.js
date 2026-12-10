// Membership + payment logic shared by several routes.
// All functions take a transaction connection `conn`.
const { HttpError, audit, notify } = require('../utils/helpers');

const PAYMENT_METHODS = ['cash', 'card', 'bkash', 'nagad', 'bank'];

async function today(conn) {
  const [[row]] = await conn.query('SELECT CURDATE() AS d');
  return row.d;
}

async function addDays(conn, date, days) {
  const [[row]] = await conn.query('SELECT DATE_ADD(?, INTERVAL ? DAY) AS d', [date, days]);
  return row.d;
}

/**
 * Create a membership for a member.
 * BR-3: a member can have only one active membership. If one is running and
 * `renew` is true, the new one is queued (status 'pending') to start the day
 * after the current one ends. Otherwise the request is rejected.
 */
async function createMembership(conn, { memberId, planId, startDate, discount = 0, renew = false, userId }) {
  // Lock the member row so two requests can't create overlapping memberships.
  const [mrows] = await conn.query(
    'SELECT m.id, m.user_id FROM members m WHERE m.id = ? AND m.is_deleted = 0 FOR UPDATE',
    [memberId]
  );
  if (!mrows.length) throw new HttpError(404, 'Member not found');
  const member = mrows[0];

  const [prows] = await conn.query('SELECT * FROM membership_plans WHERE id = ? AND is_active = 1', [planId]);
  if (!prows.length) throw new HttpError(404, 'Membership plan not found or inactive');
  const plan = prows[0];

  const d = Number(discount || 0);
  if (!Number.isFinite(d) || d < 0 || d > plan.price) throw new HttpError(400, 'Discount must be between 0 and the plan price');

  const now = await today(conn);
  const [current] = await conn.query(
    `SELECT id, end_date, status FROM memberships
      WHERE member_id = ? AND status IN ('active','pending','frozen') AND end_date >= CURDATE()
      ORDER BY end_date DESC`,
    [memberId]
  );

  let start;
  if (current.length) {
    if (!renew) {
      throw new HttpError(
        409,
        `This member already has a ${current[0].status} membership until ${current[0].end_date}. Use "Renew" to add the next one.`
      );
    }
    start = await addDays(conn, current[0].end_date, 1);
  } else {
    start = startDate || now;
    if (start < now) start = now; // never start in the past
  }
  const end = await addDays(conn, start, plan.duration_days - 1);
  const status = start <= now ? 'active' : 'pending';
  const total = Math.round((plan.price - d) * 100) / 100;

  const [r] = await conn.query(
    `INSERT INTO memberships (member_id, plan_id, start_date, end_date, total_amount, discount, status, created_by)
     VALUES (?,?,?,?,?,?,?,?)`,
    [memberId, planId, start, end, total, d, status, userId || null]
  );
  await audit(conn, userId, 'create', 'memberships', r.insertId, `${plan.name} ${start}..${end} total ${total}`);
  await notify(
    conn,
    member.user_id,
    status === 'active' ? 'Membership activated' : 'Membership renewed',
    `${plan.name} plan from ${start} to ${end}. Amount: ${total}.`,
    'membership'
  );
  return { id: r.insertId, member_id: Number(memberId), plan_name: plan.name, start_date: start, end_date: end, status, total_amount: total };
}

// Sum of payments for a membership.
async function paidAmount(conn, membershipId) {
  const [[row]] = await conn.query('SELECT COALESCE(SUM(amount),0) AS paid FROM payments WHERE membership_id = ?', [membershipId]);
  return Number(row.paid);
}

/**
 * Record a (full or partial) payment against a membership.
 * Data integrity: runs in the caller's transaction, locks the membership row,
 * and refuses payments larger than the amount still due.
 */
async function recordPayment(conn, { membershipId, amount, method = 'cash', note = null, userId }) {
  const amt = Math.round(Number(amount) * 100) / 100;
  if (!Number.isFinite(amt) || amt <= 0) throw new HttpError(400, 'Amount must be greater than 0');
  if (!PAYMENT_METHODS.includes(method)) throw new HttpError(400, `Method must be one of: ${PAYMENT_METHODS.join(', ')}`);

  const [rows] = await conn.query(
    `SELECT ms.*, m.user_id AS member_user_id FROM memberships ms
       JOIN members m ON m.id = ms.member_id
      WHERE ms.id = ? FOR UPDATE`,
    [membershipId]
  );
  if (!rows.length) throw new HttpError(404, 'Membership not found');
  const ms = rows[0];
  if (ms.status === 'cancelled') throw new HttpError(400, 'Cannot take payment for a cancelled membership');

  const paid = await paidAmount(conn, membershipId);
  const due = Math.round((ms.total_amount - paid) * 100) / 100;
  if (due <= 0) throw new HttpError(400, 'This membership is already fully paid');
  if (amt > due) throw new HttpError(400, `Amount is more than the due amount (${due})`);

  const [r] = await conn.query(
    'INSERT INTO payments (membership_id, amount, method, received_by, note) VALUES (?,?,?,?,?)',
    [membershipId, amt, method, userId || null, note]
  );
  await conn.query(
    "UPDATE payments SET receipt_no = CONCAT('RCP-', DATE_FORMAT(paid_at, '%Y%m%d'), '-', LPAD(id, 6, '0')) WHERE id = ?",
    [r.insertId]
  );
  const [[pay]] = await conn.query('SELECT * FROM payments WHERE id = ?', [r.insertId]);
  const remaining = Math.round((due - amt) * 100) / 100;
  await audit(conn, userId, 'create', 'payments', r.insertId, `membership ${membershipId} amount ${amt} ${method}`);
  await notify(
    conn,
    ms.member_user_id,
    'Payment received',
    `We received ${amt} (${method}). Receipt ${pay.receipt_no}. ${remaining > 0 ? `Remaining due: ${remaining}.` : 'Fully paid. Thank you!'}`,
    'payment'
  );
  return { ...pay, remaining_due: remaining };
}

module.exports = { createMembership, recordPayment, paidAmount, PAYMENT_METHODS };

// FR-06 / BR-8: daily membership job.
// 1) Activate queued renewals whose start date has arrived.
// 2) Mark memberships whose end date has passed as expired and notify the member.
// 3) Send renewal reminders 7, 3 and 1 days before expiry (once per day per member).
const cron = require('node-cron');
const { pool } = require('../config/db');

async function runMembershipJob() {
  const [expiredRows] = await pool.query(
    `SELECT ms.id, m.user_id, ms.end_date FROM memberships ms JOIN members m ON m.id = ms.member_id
      WHERE ms.status = 'active' AND ms.end_date < CURDATE()`
  );
  if (expiredRows.length) {
    await pool.query("UPDATE memberships SET status = 'expired' WHERE id IN (?)", [expiredRows.map((r) => r.id)]);
    for (const r of expiredRows) {
      await pool.query(
        "INSERT INTO notifications (user_id, title, message, type) VALUES (?, 'Membership expired', ?, 'membership')",
        [r.user_id, `Your membership ended on ${r.end_date}. Please renew to keep using the gym.`]
      );
    }
  }

  const [activated] = await pool.query(
    "UPDATE memberships SET status = 'active' WHERE status = 'pending' AND start_date <= CURDATE() AND end_date >= CURDATE()"
  );

  const [reminded] = await pool.query(
    `INSERT INTO notifications (user_id, title, message, type)
     SELECT m.user_id, 'Membership expiring soon',
            CONCAT('Your membership ends on ', DATE_FORMAT(ms.end_date, '%Y-%m-%d'), ' (', DATEDIFF(ms.end_date, CURDATE()), ' day(s) left). Please renew.'),
            'reminder'
       FROM memberships ms JOIN members m ON m.id = ms.member_id AND m.is_deleted = 0
      WHERE ms.status = 'active' AND DATEDIFF(ms.end_date, CURDATE()) IN (7, 3, 1)
        AND NOT EXISTS (SELECT 1 FROM memberships n WHERE n.member_id = ms.member_id AND n.status = 'pending')
        AND NOT EXISTS (SELECT 1 FROM notifications x WHERE x.user_id = m.user_id AND x.type = 'reminder' AND DATE(x.created_at) = CURDATE())`
  );

  console.log(`[membership job] expired: ${expiredRows.length}, activated: ${activated.affectedRows}, reminders: ${reminded.affectedRows}`);
}

function startJobs() {
  // Run once at startup, then every day at 00:05.
  runMembershipJob().catch((e) => console.error('[membership job] failed:', e.message));
  cron.schedule('5 0 * * *', () => runMembershipJob().catch((e) => console.error('[membership job] failed:', e.message)));
}

module.exports = { startJobs, runMembershipJob };

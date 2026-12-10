// Creates the gym_db database + tables and loads sample data.
//   npm run setup   -> create tables (if missing) and add sample data if the database is empty
//   npm run reset   -> DELETE everything and start again with fresh sample data
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

// Create the .env settings file on first run (random secret for signing login tokens).
const envPath = path.join(__dirname, '..', '.env');
if (!fs.existsSync(envPath)) {
  fs.writeFileSync(
    envPath,
    [
      'PORT=3000',
      'DB_HOST=127.0.0.1',
      'DB_PORT=3306',
      'DB_USER=root',
      'DB_PASSWORD=',
      'DB_NAME=gym_db',
      `JWT_SECRET=${crypto.randomBytes(32).toString('hex')}`,
      'JWT_EXPIRES_IN=24h',
      '',
    ].join('\n')
  );
  console.log('Created .env settings file.');
}
require('dotenv').config({ path: envPath });
const mysql = require('mysql2/promise');
const bcrypt = require('bcryptjs');

const DB = process.env.DB_NAME || 'gym_db';
const reset = process.argv.includes('--reset');

async function main() {
  const conn = await mysql.createConnection({
    host: process.env.DB_HOST || '127.0.0.1',
    port: Number(process.env.DB_PORT || 3306),
    user: process.env.DB_USER || 'root',
    password: process.env.DB_PASSWORD || '',
    multipleStatements: true,
    dateStrings: true,
  });
  console.log('Connected to MySQL.');

  if (reset) {
    await conn.query(`DROP DATABASE IF EXISTS \`${DB}\``);
    console.log(`Dropped database ${DB}.`);
  }
  let schema = fs.readFileSync(path.join(__dirname, '..', 'database', 'schema.sql'), 'utf8');
  if (DB !== 'gym_db') schema = schema.replace(/gym_db/g, DB);
  await conn.query(schema);
  console.log(`Database ${DB} and tables are ready.`);
  await conn.query(`USE \`${DB}\``);

  const [[{ n }]] = await conn.query('SELECT COUNT(*) AS n FROM users');
  if (n > 0) {
    console.log('Sample data skipped (database already has users). Use "npm run reset" to start fresh.');
    await conn.end();
    return;
  }
  await seed(conn);
  await conn.end();
  console.log('\nDone! Log in with:');
  console.log('  Admin   : admin@gym.com     / admin123');
  console.log('  Trainer : trainer1@gym.com  / trainer123');
  console.log('  Member  : member1@gym.com   / member123');
}

async function seed(conn) {
  const hash = (p) => bcrypt.hash(p, 10);
  const q = (sql, params) => conn.query(sql, params).then(([r]) => r);

  await conn.beginTransaction();
  try {
    const admin = await q("INSERT INTO users (name, email, phone, password_hash, role) VALUES ('Gym Admin','admin@gym.com','01700000000',?,'admin')", [await hash('admin123')]);

    const trainerData = [
      ['Rahim Uddin', 'trainer1@gym.com', '01711111111', 'Strength & Bodybuilding', 6, 25000, 'Certified strength coach.'],
      ['Nusrat Jahan', 'trainer2@gym.com', '01722222222', 'Yoga, Cardio & Weight Loss', 4, 22000, 'Helps members lose weight safely.'],
    ];
    const trainerIds = [];
    const trainerPw = await hash('trainer123');
    for (const [name, email, phone, spec, exp, salary, bio] of trainerData) {
      const u = await q("INSERT INTO users (name, email, phone, password_hash, role) VALUES (?,?,?,?,'trainer')", [name, email, phone, trainerPw]);
      const t = await q('INSERT INTO trainers (user_id, specialization, experience_years, salary, bio) VALUES (?,?,?,?,?)', [u.insertId, spec, exp, salary, bio]);
      trainerIds.push(t.insertId);
    }

    const plans = [
      ['Monthly', 30, 2000, 'Full gym access for 1 month'],
      ['Quarterly', 90, 5500, '3 months - save 500'],
      ['Half-Yearly', 180, 10000, '6 months - save 2000'],
      ['Yearly', 365, 18000, '12 months - best value'],
    ];
    const planIds = {};
    for (const [name, days, price, desc] of plans) {
      const r = await q('INSERT INTO membership_plans (name, duration_days, price, description) VALUES (?,?,?,?)', [name, days, price, desc]);
      planIds[name] = { id: r.insertId, days, price };
    }

    // [name, email, phone, gender, trainerIndex, plan, startedDaysAgo, payments:[[amount, method, daysAgo]]]
    const members = [
      ['Sabbir Hasan', 'member1@gym.com', '01811111111', 'male', 0, 'Monthly', 10, [[2000, 'bkash', 10]]],
      ['Ayesha Akter', 'member2@gym.com', '01822222222', 'female', 1, 'Quarterly', 30, [[3000, 'cash', 30]]],
      ['Tanvir Ahmed', 'member3@gym.com', '01833333333', 'male', 0, 'Monthly', 26, [[2000, 'cash', 26]]],
      ['Farhana Islam', 'member4@gym.com', '01844444444', 'female', null, 'Monthly', 45, [[2000, 'nagad', 45]]],
      ['Imran Khan', 'member5@gym.com', '01855555555', 'male', 1, 'Yearly', 100, [[10000, 'card', 100], [8000, 'bank', 70]]],
    ];
    const memberPw = await hash('member123');
    const memberIds = [];
    for (const [name, email, phone, gender, ti, planName, ago, pays] of members) {
      const u = await q("INSERT INTO users (name, email, phone, password_hash, role) VALUES (?,?,?,?,'member')", [name, email, phone, memberPw]);
      const m = await q(
        'INSERT INTO members (user_id, trainer_id, gender, address, emergency_contact, join_date) VALUES (?,?,?,?,?, DATE_SUB(CURDATE(), INTERVAL ? DAY))',
        [u.insertId, ti === null ? null : trainerIds[ti], gender, 'Dhaka', '01900000000', ago]
      );
      memberIds.push(m.insertId);
      const plan = planIds[planName];
      const endOffset = plan.days - 1 - ago; // days from today
      const status = endOffset < 0 ? 'expired' : 'active';
      const ms = await q(
        `INSERT INTO memberships (member_id, plan_id, start_date, end_date, total_amount, status, created_by, created_at)
         VALUES (?,?, DATE_SUB(CURDATE(), INTERVAL ? DAY), DATE_ADD(CURDATE(), INTERVAL ? DAY), ?, ?, ?, DATE_SUB(NOW(), INTERVAL ? DAY))`,
        [m.insertId, plan.id, ago, endOffset, plan.price, status, admin.insertId, ago]
      );
      for (const [amount, method, payAgo] of pays) {
        const p = await q(
          'INSERT INTO payments (membership_id, amount, method, paid_at, received_by) VALUES (?,?,?, DATE_SUB(NOW(), INTERVAL ? DAY), ?)',
          [ms.insertId, amount, method, payAgo, admin.insertId]
        );
        await q("UPDATE payments SET receipt_no = CONCAT('RCP-', DATE_FORMAT(paid_at, '%Y%m%d'), '-', LPAD(id, 6, '0')) WHERE id = ?", [p.insertId]);
      }
      await q("INSERT INTO notifications (user_id, title, message, type) VALUES (?, 'Welcome!', ?, 'info')", [u.insertId, `Welcome to the gym, ${name}.`]);
    }

    // Attendance for the last 14 days (members 1, 2, 3, 5 are active).
    const active = [memberIds[0], memberIds[1], memberIds[2], memberIds[4]];
    for (let day = 14; day >= 1; day--) {
      for (const [i, mid] of active.entries()) {
        if ((day + i) % 3 === 0) continue; // skip some days
        const hour = 6 + ((day * 3 + i * 5) % 14);
        const mins = 45 + ((day + i * 7) % 60);
        await q(
          `INSERT INTO attendance (member_id, check_in, check_out)
           VALUES (?, DATE_ADD(DATE_SUB(CURDATE(), INTERVAL ? DAY), INTERVAL ? HOUR),
                      DATE_ADD(DATE_ADD(DATE_SUB(CURDATE(), INTERVAL ? DAY), INTERVAL ? HOUR), INTERVAL ? MINUTE))`,
          [mid, day, hour, day, hour, mins]
        );
      }
    }

    const exercises = [
      ['Bench Press', 'Chest', 'Lower the bar to mid-chest, press up until arms are straight.'],
      ['Push-ups', 'Chest', 'Keep body straight, lower chest to the floor, push up.'],
      ['Squat', 'Legs', 'Feet shoulder-width, sit back and down, keep chest up.'],
      ['Leg Press', 'Legs', 'Push the platform away without locking knees.'],
      ['Deadlift', 'Back', 'Hinge at hips, keep back flat, lift with legs and hips.'],
      ['Lat Pulldown', 'Back', 'Pull the bar to upper chest, squeeze shoulder blades.'],
      ['Shoulder Press', 'Shoulders', 'Press dumbbells overhead, do not arch the back.'],
      ['Lateral Raise', 'Shoulders', 'Raise arms to the side up to shoulder height.'],
      ['Bicep Curl', 'Arms', 'Keep elbows close to the body, curl the weight up.'],
      ['Tricep Dips', 'Arms', 'Lower body by bending elbows, push back up.'],
      ['Plank', 'Core', 'Hold a straight line from head to heels.'],
      ['Treadmill Run', 'Cardio', '20-30 minutes at a steady pace.'],
    ];
    const exIds = {};
    for (const [name, group, ins] of exercises) {
      const r = await q('INSERT INTO exercises (name, muscle_group, instructions) VALUES (?,?,?)', [name, group, ins]);
      exIds[name] = r.insertId;
    }

    // Workout plan for member 1 from trainer 1.
    const wp = await q(
      "INSERT INTO workout_plans (member_id, trainer_id, title, goal, start_date, end_date) VALUES (?,?,'Beginner Strength - 3 days','Build basic strength',DATE_SUB(CURDATE(), INTERVAL 9 DAY),DATE_ADD(CURDATE(), INTERVAL 19 DAY))",
      [memberIds[0], trainerIds[0]]
    );
    const items = [
      [1, 'Bench Press', 3, '10'], [1, 'Push-ups', 3, '12'], [1, 'Plank', 3, '45 sec'],
      [3, 'Squat', 4, '10'], [3, 'Leg Press', 3, '12'], [3, 'Treadmill Run', 1, '20 min'],
      [5, 'Deadlift', 3, '8'], [5, 'Lat Pulldown', 3, '10'], [5, 'Bicep Curl', 3, '12'],
    ];
    for (const [day, ex, sets, reps] of items) {
      await q('INSERT INTO workout_exercises (plan_id, exercise_id, day_of_week, sets, reps, rest_seconds) VALUES (?,?,?,?,?,60)', [wp.insertId, exIds[ex], day, sets, reps]);
    }

    // Progress for member 1.
    for (const [ago, w, fat] of [[9, 78.5, 22], [5, 77.8, 21.5], [1, 77.0, 21]]) {
      const bmi = Math.round((w / (1.75 * 1.75)) * 100) / 100;
      await q(
        'INSERT INTO progress_records (member_id, trainer_id, record_date, weight, height, bmi, body_fat, notes) VALUES (?,?,DATE_SUB(CURDATE(), INTERVAL ? DAY),?,175,?,?,?)',
        [memberIds[0], trainerIds[0], ago, w, bmi, fat, ago === 1 ? 'Good progress, keep it up' : null]
      );
    }

    // Expenses for this month and last month.
    for (const [cat, amount, ago, note] of [
      ['rent', 30000, 2, 'Monthly rent'], ['utilities', 6500, 3, 'Electricity bill'], ['salary', 47000, 1, 'Trainer salaries'],
      ['equipment', 12000, 35, 'New dumbbells'], ['rent', 30000, 32, 'Monthly rent'], ['maintenance', 2500, 40, 'Treadmill repair'],
    ]) {
      await q('INSERT INTO expenses (category, amount, expense_date, note, created_by) VALUES (?,?,DATE_SUB(CURDATE(), INTERVAL ? DAY),?,?)', [cat, amount, ago, note, admin.insertId]);
    }

    await conn.commit();
    console.log('Sample data added: 1 admin, 2 trainers, 5 members, 4 plans, payments, attendance, workouts, expenses.');
  } catch (e) {
    await conn.rollback();
    throw e;
  }
}

main().catch((e) => {
  if (e.code === 'ECONNREFUSED') console.error('\nCannot connect to MySQL. Open XAMPP Control Panel and click Start next to MySQL.');
  else console.error('\nSetup failed:', e.message);
  process.exit(1);
});

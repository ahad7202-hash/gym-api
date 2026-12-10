// FR-09 Workout management (exercise library + plans) and FR-12 progress tracking.
const express = require('express');
const { pool, withTransaction } = require('../config/db');
const { authorize } = require('../middleware/auth');
const { asyncHandler, requireFields, HttpError, toNumber, isValidDate, audit, notify, assertMemberAccess } = require('../utils/helpers');

// ---------------- Exercise library: /api/exercises ----------------
const exercises = express.Router();

exercises.get('/', asyncHandler(async (req, res) => {
  const [rows] = await pool.query('SELECT * FROM exercises ORDER BY muscle_group, name');
  res.json(rows);
}));

exercises.post('/', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  requireFields(req.body, ['name']);
  const [r] = await pool.query('INSERT INTO exercises (name, muscle_group, instructions) VALUES (?,?,?)', [
    String(req.body.name).trim(), req.body.muscle_group || null, req.body.instructions || null,
  ]);
  res.status(201).json({ id: r.insertId });
}));

exercises.delete('/:id', authorize('admin'), asyncHandler(async (req, res) => {
  const [[used]] = await pool.query('SELECT COUNT(*) AS n FROM workout_exercises WHERE exercise_id = ?', [req.params.id]);
  if (used.n > 0) throw new HttpError(409, 'This exercise is used in workout plans and cannot be deleted');
  await pool.query('DELETE FROM exercises WHERE id = ?', [req.params.id]);
  res.json({ message: 'Exercise deleted' });
}));

// ---------------- Workout plans: /api/workouts ----------------
const workouts = express.Router();

function readItems(items) {
  if (!Array.isArray(items) || !items.length) throw new HttpError(400, 'Add at least one exercise');
  return items.map((it, i) => {
    const day = Number(it.day_of_week);
    if (!(day >= 1 && day <= 7)) throw new HttpError(400, `Exercise ${i + 1}: day_of_week must be 1-7`);
    if (!it.exercise_id) throw new HttpError(400, `Exercise ${i + 1}: exercise_id is required`);
    return [Number(it.exercise_id), day, toNumber(it.sets ?? 3, 'sets', { min: 1 }), String(it.reps ?? '10'),
      toNumber(it.rest_seconds ?? 60, 'rest_seconds', { min: 0 }), it.notes || null];
  });
}

async function loadPlanForEdit(req, conn, id) {
  const [[p]] = await conn.query('SELECT * FROM workout_plans WHERE id = ?', [id]);
  if (!p) throw new HttpError(404, 'Workout plan not found');
  await assertMemberAccess(req, p.member_id, conn);
  return p;
}

// POST /api/workouts { member_id, title, goal, start_date, end_date, exercises: [{exercise_id, day_of_week, sets, reps, rest_seconds, notes}] }
workouts.post('/', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['member_id', 'title']);
  for (const f of ['start_date', 'end_date']) if (b[f] && !isValidDate(b[f])) throw new HttpError(400, `${f} must be YYYY-MM-DD`);
  const items = readItems(b.exercises);
  const id = await withTransaction(async (conn) => {
    const m = await assertMemberAccess(req, b.member_id, conn);
    const [r] = await conn.query(
      'INSERT INTO workout_plans (member_id, trainer_id, title, goal, start_date, end_date) VALUES (?,?,?,?,?,?)',
      [m.id, req.user.trainer_id || m.trainer_id || null, String(b.title).trim(), b.goal || null, b.start_date || null, b.end_date || null]
    );
    await conn.query(
      'INSERT INTO workout_exercises (plan_id, exercise_id, day_of_week, sets, reps, rest_seconds, notes) VALUES ?',
      [items.map((v) => [r.insertId, ...v])]
    );
    await audit(conn, req.user.id, 'create', 'workout_plans', r.insertId);
    await notify(conn, m.user_id, 'New workout plan', `Your trainer created "${b.title}". Open Workouts to see it.`, 'workout');
    return r.insertId;
  });
  res.status(201).json({ id });
}));

// PUT /api/workouts/:id  - replace details and exercises
workouts.put('/:id', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['title']);
  const items = readItems(b.exercises);
  await withTransaction(async (conn) => {
    const p = await loadPlanForEdit(req, conn, req.params.id);
    await conn.query('UPDATE workout_plans SET title = ?, goal = ?, start_date = ?, end_date = ? WHERE id = ?',
      [String(b.title).trim(), b.goal || null, b.start_date || null, b.end_date || null, p.id]);
    await conn.query('DELETE FROM workout_exercises WHERE plan_id = ?', [p.id]);
    await conn.query(
      'INSERT INTO workout_exercises (plan_id, exercise_id, day_of_week, sets, reps, rest_seconds, notes) VALUES ?',
      [items.map((v) => [p.id, ...v])]
    );
    const [[m]] = await conn.query('SELECT user_id FROM members WHERE id = ?', [p.member_id]);
    await notify(conn, m.user_id, 'Workout plan updated', `"${b.title}" was updated by your trainer.`, 'workout');
    await audit(conn, req.user.id, 'update', 'workout_plans', p.id);
  });
  res.json({ message: 'Workout plan updated' });
}));

workouts.delete('/:id', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  await withTransaction(async (conn) => {
    const p = await loadPlanForEdit(req, conn, req.params.id);
    await conn.query('DELETE FROM workout_plans WHERE id = ?', [p.id]);
    await audit(conn, req.user.id, 'delete', 'workout_plans', p.id);
  });
  res.json({ message: 'Workout plan deleted' });
}));

// ---------------- Progress: /api/progress ----------------
const progress = express.Router();

// POST /api/progress { member_id, record_date?, weight, height, body_fat, notes }
progress.post('/', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  const b = req.body;
  requireFields(b, ['member_id']);
  if (b.record_date && !isValidDate(b.record_date)) throw new HttpError(400, 'record_date must be YYYY-MM-DD');
  const weight = toNumber(b.weight, 'weight', { min: 1, allowEmpty: true });
  const height = toNumber(b.height, 'height (cm)', { min: 30, allowEmpty: true });
  const bodyFat = toNumber(b.body_fat, 'body_fat', { min: 0, allowEmpty: true });
  if (weight === null && bodyFat === null && !b.notes) throw new HttpError(400, 'Enter weight, body fat or a note');
  const m = await assertMemberAccess(req, b.member_id);
  const bmi = weight && height ? Math.round((weight / ((height / 100) ** 2)) * 100) / 100 : null;
  const [r] = await pool.query(
    `INSERT INTO progress_records (member_id, trainer_id, record_date, weight, height, bmi, body_fat, notes)
     VALUES (?,?,COALESCE(?, CURDATE()),?,?,?,?,?)`,
    [m.id, req.user.trainer_id || null, b.record_date || null, weight, height, bmi, bodyFat, b.notes || null]
  );
  await notify(pool, m.user_id, 'Progress updated', `New progress record${bmi ? ` (BMI ${bmi})` : ''}.`, 'progress');
  res.status(201).json({ id: r.insertId, bmi });
}));

progress.delete('/:id', authorize('admin', 'trainer'), asyncHandler(async (req, res) => {
  const [[p]] = await pool.query('SELECT * FROM progress_records WHERE id = ?', [req.params.id]);
  if (!p) throw new HttpError(404, 'Record not found');
  await assertMemberAccess(req, p.member_id);
  await pool.query('DELETE FROM progress_records WHERE id = ?', [p.id]);
  res.json({ message: 'Record deleted' });
}));

// ---------------- Workout sessions (timer): /api/workout-sessions ----------------
// A member finishes a workout in the app's timer; the session is saved here so the
// member (and their trainer/admin) can see workout history and weekly totals.
const sessions = express.Router();

const SESSIONS_TABLE = `CREATE TABLE IF NOT EXISTS workout_sessions (
  id               INT AUTO_INCREMENT PRIMARY KEY,
  member_id        INT NOT NULL,
  plan_id          INT NULL,
  title            VARCHAR(150),
  day_of_week      TINYINT NULL,
  started_at       DATETIME NOT NULL,
  duration_seconds INT NOT NULL DEFAULT 0,
  exercises_done   INT NOT NULL DEFAULT 0,
  exercises_total  INT NOT NULL DEFAULT 0,
  sets_done        INT NOT NULL DEFAULT 0,
  created_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_ws_member FOREIGN KEY (member_id) REFERENCES members(id),
  CONSTRAINT fk_ws_plan   FOREIGN KEY (plan_id)   REFERENCES workout_plans(id) ON DELETE SET NULL,
  INDEX idx_ws_member_start (member_id, started_at)
) ENGINE=InnoDB`;

let tableReady = false;
async function ensureSessionsTable() {
  if (tableReady) return;
  await pool.query(SESSIONS_TABLE);
  tableReady = true;
}

// POST /api/workout-sessions { member_id?, plan_id, title, day_of_week, duration_seconds, exercises_done, exercises_total, sets_done }
sessions.post('/', asyncHandler(async (req, res) => {
  await ensureSessionsTable();
  const b = req.body;
  const memberId = req.user.role === 'member' ? req.user.member_id : b.member_id;
  if (!memberId) throw new HttpError(400, 'member_id is required');
  await assertMemberAccess(req, memberId);
  const duration = toNumber(b.duration_seconds ?? 0, 'duration_seconds', { min: 0 });
  if (duration > 24 * 3600) throw new HttpError(400, 'duration_seconds is too long');
  const day = b.day_of_week ? Number(b.day_of_week) : null;
  if (day !== null && !(day >= 1 && day <= 7)) throw new HttpError(400, 'day_of_week must be 1-7');
  let planId = b.plan_id ? Number(b.plan_id) : null;
  if (planId) {
    const [[p]] = await pool.query('SELECT id FROM workout_plans WHERE id = ? AND member_id = ?', [planId, memberId]);
    if (!p) planId = null;
  }
  const [r] = await pool.query(
    `INSERT INTO workout_sessions (member_id, plan_id, title, day_of_week, started_at, duration_seconds, exercises_done, exercises_total, sets_done)
     VALUES (?,?,?,?, NOW() - INTERVAL ? SECOND, ?,?,?,?)`,
    [memberId, planId, b.title ? String(b.title).slice(0, 150) : null, day, duration, duration,
      toNumber(b.exercises_done ?? 0, 'exercises_done', { min: 0 }),
      toNumber(b.exercises_total ?? 0, 'exercises_total', { min: 0 }),
      toNumber(b.sets_done ?? 0, 'sets_done', { min: 0 })]
  );
  res.status(201).json({ id: r.insertId });
}));

// GET /api/workout-sessions?member_id=  -> { sessions: [...last 30], week: { count, minutes }, total: { count, minutes } }
sessions.get('/', asyncHandler(async (req, res) => {
  await ensureSessionsTable();
  const memberId = req.user.role === 'member' ? req.user.member_id : req.query.member_id;
  if (!memberId) throw new HttpError(400, 'member_id is required');
  await assertMemberAccess(req, memberId);
  const [rows] = await pool.query(
    'SELECT * FROM workout_sessions WHERE member_id = ? ORDER BY started_at DESC LIMIT 30', [memberId]);
  const [[week]] = await pool.query(
    `SELECT COUNT(*) AS count, COALESCE(ROUND(SUM(duration_seconds) / 60), 0) AS minutes
       FROM workout_sessions WHERE member_id = ? AND started_at >= CURDATE() - INTERVAL WEEKDAY(CURDATE()) DAY`, [memberId]);
  const [[total]] = await pool.query(
    'SELECT COUNT(*) AS count, COALESCE(ROUND(SUM(duration_seconds) / 60), 0) AS minutes FROM workout_sessions WHERE member_id = ?', [memberId]);
  res.json({ sessions: rows, week, total });
}));

module.exports = { exercises, workouts, progress, sessions, ensureSessionsTable };

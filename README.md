# 🏋️ Gym Management System

A mobile app for running a gym: **members, memberships, payments, attendance, trainers, workout plans and progress**. It has three roles (Admin, Trainer, Member) and an online server, so it works from anywhere.

| | |
|---|---|
| **Mobile app** | Flutter (Android), Material 3 |
| **Server (this repository)** | Node.js + Express REST API |
| **Database** | MySQL (TiDB Cloud online, XAMPP MySQL for local development) |
| **Hosting** | Render (API) + TiDB Cloud Starter (database), both on free plans |
| **Live API** | `https://gym-api-jz9k.onrender.com/api` (health check: `/api/health`) |

> This repository holds **both parts**: the **server (API)** at the top level, and the **Flutter app** in [`gym_app/`](gym_app/) (it has [its own README](gym_app/README.md)). The app talks to the server over HTTPS.

## Project team

| Name | Student ID |
|---|---|
| Sabbir Hasan Ahad | 0242310005171018 |
| Farhan Israk Akash | 221-50-111 |

---

## 1. Features

### 👤 Member
- Sign up in the app, log in, and reset a forgotten password with a 6-digit email code
- Home screen: membership status and days left, **Check in / Check out**, weekly stats
- **Today's workout** from the trainer's plan
- **Guided workout timer**:
  - set counter, rest countdown between sets, total session stopwatch
  - countdown for timed exercises (e.g. *Plank 45 s*, *Treadmill 20 min*)
  - vibration and click alerts in the last seconds
  - every finished session is saved to history
- **Animated exercise demos**: a moving figure for 12 exercises (squat, bench press, deadlift, plank…), with numbered form tips and the trainer's notes
- History of workouts, payments, attendance and memberships; body progress records
- Notifications (expiry reminders, announcements)

### 🏃 Trainer
- See assigned members and their details
- Build weekly **workout plans** (exercises, sets, reps or time, rest, notes per day)
- Record member **progress** (weight, body fat, measurements)
- Send announcements to members

### 🛠️ Admin
- Dashboard with key numbers (members, active memberships, revenue and expenses this month, total dues, expiring memberships, check-ins today, who is in the gym now)
- Manage **members**, **trainers** and **membership plans**
- Sell, freeze, unfreeze and cancel **memberships**; record **payments** (cash, card, bKash, Nagad, bank) and track dues
- Attendance log, **expenses**, monthly **reports**
- Assign trainers to members

---

## 2. Business rules (enforced by the server)

- One role per user (admin / trainer / member); every API call checks the role.
- A member can have **only one active membership**. Buying another while one is running queues it as *pending*, and it starts automatically when the current one ends.
- Check-in only with an **active** membership; no double check-in.
- Payments can't be more than what is still due on a membership.
- **Daily job:** memberships past their end date become *expired*, queued ones are activated, and reminders go out **7, 3 and 1 day(s)** before expiry.
- Passwords are stored only as **bcrypt hashes**. Logins use **JWT** tokens.
- Password reset codes: 6 digits, valid **10 minutes**, max **5 wrong tries**, max **3 codes per 15 minutes**.
- Important actions (create, update, delete, payments) are written to an **audit log**.

---

## 3. Architecture

```mermaid
flowchart LR
    A["📱 Flutter app<br/>(Android)"] -- "HTTPS + JWT" --> B["🖥️ Node.js / Express API<br/>Render (Singapore)"]
    B -- "TLS (encrypted)" --> C[("🗄️ MySQL database<br/>TiDB Cloud (Singapore)")]
    B -. "reset codes" .-> D["✉️ Email (SMTP / Gmail)"]
```

- The app stores the login token on the phone and sends it with every request.
- The server checks the token and role, runs the business rules, and reads and writes the database.
- The free Render server sleeps after 15 minutes without traffic. The first request after that takes up to about a minute, and the app shows *"Waking up the gym server…"* meanwhile.

---

## 4. Database (MySQL)

16 tables, with foreign keys between them:

| Table | Purpose |
|---|---|
| `users` | Everyone who can log in (name, email, bcrypt password, role) |
| `members` / `trainers` | Extra details for each role |
| `membership_plans` | Plans for sale (e.g. Monthly, Quarterly): duration and price |
| `memberships` | A plan sold to a member: dates, status (pending, active, expired, frozen, cancelled), total |
| `payments` | Payments against memberships |
| `attendance` | Check-in / check-out times |
| `exercises` | Exercise library (name, muscle group, instructions) |
| `workout_plans` / `workout_exercises` | A member's weekly plan and the exercises for each day |
| `workout_sessions` | Workouts finished with the app's timer (duration, sets done) |
| `progress_records` | Weight, body fat and measurements over time |
| `notifications` | Messages to users |
| `expenses` | Gym expenses |
| `password_resets` | Hashed reset codes (expire after 10 minutes) |
| `audit_logs` | Who did what, and when |

The full schema is in [`database/schema.sql`](database/schema.sql).

---

## 5. API overview

Base URL: `/api`. Except `auth`, every route needs the header `Authorization: Bearer <token>`.

| Area | Endpoints | Who |
|---|---|---|
| Auth | `POST /auth/login`, `POST /auth/register`, `GET /auth/me`, `PUT /auth/profile`, `PUT /auth/password`, `POST /auth/forgot-password`, `POST /auth/reset-password` | Everyone |
| Members | `GET/POST /members`, `GET/PUT/DELETE /members/:id`, `PUT /members/:id/trainer`, `GET /members/:id/{memberships, payments, attendance, workouts, progress}` | Admin (trainer: read). Members see only their own data |
| Trainers | `GET/POST /trainers`, `GET/PUT/DELETE /trainers/:id` | Admin (trainer: read) |
| Plans | `GET/POST /plans`, `PUT/DELETE /plans/:id` | Admin (everyone can read) |
| Memberships | `POST /memberships`, `PUT /memberships/:id/{freeze, unfreeze, cancel}`, `GET /memberships/expiring` | Admin |
| Payments | `GET/POST /payments`, `GET /payments/due` | Admin |
| Attendance | `POST /attendance/check-in`, `POST /attendance/check-out`, `GET /attendance` | Member / Admin, Trainer |
| Workouts | `GET/POST /exercises`, `POST/PUT/DELETE /workouts`, `POST/DELETE /progress` | Trainer, Admin |
| Workout timer | `GET/POST /workout-sessions` | Member (own) |
| Notifications | `GET /notifications`, `PUT /notifications/:id/read`, `PUT /notifications/read-all`, `POST /notifications/announce` | Everyone / Admin, Trainer |
| Expenses & reports | `GET/POST/DELETE /expenses`, `GET /reports/dashboard`, `GET /reports/monthly` | Admin |
| Health | `GET /health` | Public |

---

## 6. Project structure (this repository)

```
gym-api/
├── gym_app/                # 📱 Flutter app (screens, workout timer, demos) - see gym_app/README.md
├── server.js               # Express app: routes, error handling, start-up, watchdog
├── config/db.js            # MySQL pool (local XAMPP or TiDB via DATABASE_URL, TLS)
├── middleware/auth.js      # JWT check + role check (authorize)
├── routes/                 # One file per area (auth, members, payments, …)
├── services/
│   ├── membershipService.js  # Membership and payment rules
│   └── mailer.js             # Sends password reset codes by email
├── jobs/expiry.js          # Daily membership job (expire, activate, remind)
├── utils/helpers.js        # Validation, errors, audit log, notifications
├── database/schema.sql     # All tables
└── scripts/
    ├── setup.js            # Local setup: create tables + demo data
    └── copy_to_cloud.js    # One-time copy of local data to TiDB Cloud
```

---

## 7. Running it

### Online (current setup)
1. **Database:** TiDB Cloud Starter instance `gym-db` (Singapore, $0 spending limit).
2. **Server:** a Render web service built from this repository (`npm install`, then `npm start`) with these environment variables:

   | Variable | Value |
   |---|---|
   | `DATABASE_URL` | TiDB connection string (kept secret in Render, never in this repo) |
   | `DB_NAME` | `gym_db` |
   | `TZ` | `Asia/Dhaka` |

   Optional, for emailing reset codes: `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS`, `MAIL_FROM` (see [`env_email_example.txt`](env_email_example.txt)).
3. **App:** built with the server address baked in:
   `flutter build apk --release --dart-define=API_URL=https://gym-api-jz9k.onrender.com/api`

### Local (development on a PC)
1. Start MySQL (XAMPP).
2. In this folder: `npm install`, then `npm run setup` (creates `gym_db`, the tables and demo data), then `npm start`.
3. The API runs at `http://localhost:3000/api`. A phone on the same Wi-Fi finds the PC by itself (UDP auto-discovery).

---

## 8. Security

- HTTPS between app and server; TLS between server and database.
- bcrypt-hashed passwords; JWT logins; role checks on every route.
- No secrets in this repository: database and email passwords live only in Render's encrypted environment variables.
- Members can only read their own records.

---

## 9. Demo accounts

The database includes demo users for testing: an **admin**, two **trainers** and several **members** (for example `admin@gym.com`, `trainer1@gym.com`, `member1@gym.com`). Passwords are shared with the course teacher separately and are not stored in this repository.

---

*Developed by **Sabbir Hasan Ahad** (0242310005171018) and **Farhan Israk Akash** (221-50-111). Course project: Gym Management System (Flutter + Node.js + MySQL).*

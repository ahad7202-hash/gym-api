-- Gym Management System - MySQL / MariaDB schema
-- Database: gym_db  (InnoDB for foreign keys + transactions, utf8mb4)

CREATE DATABASE IF NOT EXISTS gym_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE gym_db;

-- Everyone who can log in. One role per user (BR-1).
CREATE TABLE IF NOT EXISTS users (
  id              INT AUTO_INCREMENT PRIMARY KEY,
  name            VARCHAR(100) NOT NULL,
  email           VARCHAR(150) NOT NULL UNIQUE,
  phone           VARCHAR(30),
  password_hash   VARCHAR(255) NOT NULL,
  role            ENUM('admin','trainer','member') NOT NULL,
  is_active       TINYINT(1) NOT NULL DEFAULT 1,
  failed_attempts INT NOT NULL DEFAULT 0,
  locked_until    DATETIME NULL,
  created_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_users_role (role)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS trainers (
  id               INT AUTO_INCREMENT PRIMARY KEY,
  user_id          INT NOT NULL UNIQUE,
  specialization   VARCHAR(150),
  experience_years INT DEFAULT 0,
  salary           DECIMAL(10,2) DEFAULT 0,
  bio              TEXT,
  CONSTRAINT fk_trainers_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- A trainer can manage many members (BR-5).
CREATE TABLE IF NOT EXISTS members (
  id                INT AUTO_INCREMENT PRIMARY KEY,
  user_id           INT NOT NULL UNIQUE,
  trainer_id        INT NULL,
  gender            ENUM('male','female','other') NULL,
  dob               DATE NULL,
  address           VARCHAR(255),
  emergency_contact VARCHAR(100),
  join_date         DATE NOT NULL,
  is_deleted        TINYINT(1) NOT NULL DEFAULT 0,
  CONSTRAINT fk_members_user    FOREIGN KEY (user_id)    REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_members_trainer FOREIGN KEY (trainer_id) REFERENCES trainers(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS membership_plans (
  id            INT AUTO_INCREMENT PRIMARY KEY,
  name          VARCHAR(100) NOT NULL,
  duration_days INT NOT NULL,
  price         DECIMAL(10,2) NOT NULL,
  description   VARCHAR(255),
  is_active     TINYINT(1) NOT NULL DEFAULT 1,
  CONSTRAINT chk_plan_duration CHECK (duration_days > 0),
  CONSTRAINT chk_plan_price    CHECK (price >= 0)
) ENGINE=InnoDB;

-- One member can have many memberships over time (BR-2).
-- Only one may be active at a time (BR-3, enforced in the API inside a transaction).
CREATE TABLE IF NOT EXISTS memberships (
  id           INT AUTO_INCREMENT PRIMARY KEY,
  member_id    INT NOT NULL,
  plan_id      INT NOT NULL,
  start_date   DATE NOT NULL,
  end_date     DATE NOT NULL,
  total_amount DECIMAL(10,2) NOT NULL,
  discount     DECIMAL(10,2) NOT NULL DEFAULT 0,
  status       ENUM('pending','active','expired','frozen','cancelled') NOT NULL DEFAULT 'active',
  frozen_at    DATE NULL,
  created_by   INT NULL,
  created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_ms_member FOREIGN KEY (member_id) REFERENCES members(id),
  CONSTRAINT fk_ms_plan   FOREIGN KEY (plan_id)   REFERENCES membership_plans(id),
  CONSTRAINT fk_ms_user   FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL,
  CONSTRAINT chk_ms_dates CHECK (end_date >= start_date),
  CONSTRAINT chk_ms_total CHECK (total_amount >= 0),
  INDEX idx_ms_member_status (member_id, status),
  INDEX idx_ms_end (end_date)
) ENGINE=InnoDB;

-- A membership can have many payments (BR-4).
CREATE TABLE IF NOT EXISTS payments (
  id            INT AUTO_INCREMENT PRIMARY KEY,
  membership_id INT NOT NULL,
  amount        DECIMAL(10,2) NOT NULL,
  method        ENUM('cash','card','bkash','nagad','bank') NOT NULL DEFAULT 'cash',
  paid_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  receipt_no    VARCHAR(40) NULL UNIQUE,
  received_by   INT NULL,
  note          VARCHAR(255),
  CONSTRAINT fk_pay_ms   FOREIGN KEY (membership_id) REFERENCES memberships(id),
  CONSTRAINT fk_pay_user FOREIGN KEY (received_by)   REFERENCES users(id) ON DELETE SET NULL,
  CONSTRAINT chk_pay_amount CHECK (amount > 0),
  INDEX idx_pay_paid_at (paid_at)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS attendance (
  id        INT AUTO_INCREMENT PRIMARY KEY,
  member_id INT NOT NULL,
  check_in  DATETIME NOT NULL,
  check_out DATETIME NULL,
  CONSTRAINT fk_att_member FOREIGN KEY (member_id) REFERENCES members(id),
  INDEX idx_att_member_in (member_id, check_in),
  INDEX idx_att_in (check_in)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS exercises (
  id           INT AUTO_INCREMENT PRIMARY KEY,
  name         VARCHAR(100) NOT NULL,
  muscle_group VARCHAR(50),
  instructions TEXT
) ENGINE=InnoDB;

-- A member can receive many workout plans (BR-6).
CREATE TABLE IF NOT EXISTS workout_plans (
  id         INT AUTO_INCREMENT PRIMARY KEY,
  member_id  INT NOT NULL,
  trainer_id INT NULL,
  title      VARCHAR(150) NOT NULL,
  goal       VARCHAR(255),
  start_date DATE NULL,
  end_date   DATE NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_wp_member  FOREIGN KEY (member_id)  REFERENCES members(id),
  CONSTRAINT fk_wp_trainer FOREIGN KEY (trainer_id) REFERENCES trainers(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS workout_exercises (
  id           INT AUTO_INCREMENT PRIMARY KEY,
  plan_id      INT NOT NULL,
  exercise_id  INT NOT NULL,
  day_of_week  TINYINT NOT NULL,          -- 1 = Monday ... 7 = Sunday
  sets         INT DEFAULT 3,
  reps         VARCHAR(20) DEFAULT '10',
  rest_seconds INT DEFAULT 60,
  notes        VARCHAR(255),
  CONSTRAINT fk_we_plan     FOREIGN KEY (plan_id)     REFERENCES workout_plans(id) ON DELETE CASCADE,
  CONSTRAINT fk_we_exercise FOREIGN KEY (exercise_id) REFERENCES exercises(id),
  CONSTRAINT chk_we_day CHECK (day_of_week BETWEEN 1 AND 7)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS progress_records (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  member_id   INT NOT NULL,
  trainer_id  INT NULL,
  record_date DATE NOT NULL,
  weight      DECIMAL(5,2),
  height      DECIMAL(5,2),
  bmi         DECIMAL(5,2),
  body_fat    DECIMAL(5,2),
  notes       VARCHAR(255),
  CONSTRAINT fk_pr_member  FOREIGN KEY (member_id)  REFERENCES members(id),
  CONSTRAINT fk_pr_trainer FOREIGN KEY (trainer_id) REFERENCES trainers(id) ON DELETE SET NULL,
  INDEX idx_pr_member_date (member_id, record_date)
) ENGINE=InnoDB;

-- "Forgot password?" codes (created automatically by the API too).
CREATE TABLE IF NOT EXISTS password_resets (
  id         INT AUTO_INCREMENT PRIMARY KEY,
  user_id    INT NOT NULL,
  code_hash  VARCHAR(255) NOT NULL,        -- bcrypt hash of the 6-digit code
  expires_at DATETIME NOT NULL,            -- NOW() + 10 minutes
  attempts   INT NOT NULL DEFAULT 0,       -- wrong codes typed (max 5)
  used       TINYINT(1) NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_reset_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  INDEX idx_reset_user (user_id, used, expires_at)
) ENGINE=InnoDB;

-- Workouts done with the app's timer (created automatically by the API too).
CREATE TABLE IF NOT EXISTS workout_sessions (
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
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS notifications (
  id         INT AUTO_INCREMENT PRIMARY KEY,
  user_id    INT NOT NULL,
  title      VARCHAR(150) NOT NULL,
  message    TEXT NOT NULL,
  type       VARCHAR(30) NOT NULL DEFAULT 'info',
  is_read    TINYINT(1) NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_notif_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  INDEX idx_notif_user (user_id, is_read)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS expenses (
  id           INT AUTO_INCREMENT PRIMARY KEY,
  category     VARCHAR(50) NOT NULL,
  amount       DECIMAL(10,2) NOT NULL,
  expense_date DATE NOT NULL,
  note         VARCHAR(255),
  created_by   INT NULL,
  CONSTRAINT fk_exp_user FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL,
  CONSTRAINT chk_exp_amount CHECK (amount > 0),
  INDEX idx_exp_date (expense_date)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS audit_logs (
  id         INT AUTO_INCREMENT PRIMARY KEY,
  user_id    INT NULL,
  action     VARCHAR(50) NOT NULL,
  table_name VARCHAR(50) NOT NULL,
  record_id  INT NULL,
  details    VARCHAR(500),
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_audit_created (created_at)
) ENGINE=InnoDB;

# 📱 Gym Manager: Flutter app

The Android app of the **Gym Management System**. It talks to the Node.js API in the folder above this one (see the [main README](../README.md)).

| | |
|---|---|
| Framework | Flutter (Dart 3), Material 3 |
| Packages | `http` (API calls), `provider` (login state), `shared_preferences` (saved login and server address) |
| Server | `https://gym-api-jz9k.onrender.com/api`, set at build time with `--dart-define=API_URL=...` |

## Screens by role

| Role | Screens |
|---|---|
| **Everyone** | Login (gradient design, demo account shortcuts, server settings ⚙), Sign up (members), Forgot password (email code + new password), Profile, Notifications |
| **Member** | Home (membership status, check in/out, weekly stats, today's workout), Workouts (weekly plan, *Start* per day), **Workout timer**, History (workouts, payments, attendance, memberships), Progress |
| **Trainer** | My members, member details, workout plan builder, exercise library, progress entry |
| **Admin** | Dashboard, members (add/edit, sell membership, take payment), trainers, plans, attendance, payments, expenses, reports |

## Folder structure

```
gym_app/
├── pubspec.yaml                  # App name, version, packages
├── lib/
│   ├── main.dart                 # Starts the app, picks the screen for the user's role
│   ├── api.dart                  # HTTP client: adds the login token, error messages,
│   │                             #   longer waits for the online server (wake-up)
│   ├── auth.dart                 # Login / sign-up / logout state (Provider)
│   ├── discovery_io.dart         # Local mode: finds the PC server on the Wi-Fi by itself
│   ├── utils.dart                # Formatting, validators, shared small widgets
│   ├── screens/
│   │   ├── login_screen.dart, signup_screen.dart, forgot_password_screen.dart
│   │   ├── admin/                # Admin area (dashboard, members, payments, reports…)
│   │   ├── trainer/              # Trainer area
│   │   ├── member/
│   │   │   ├── member_shell.dart           # Member home, workouts, history tabs
│   │   │   └── workout_session_screen.dart # Guided workout timer
│   │   └── …                     # Member details, workout builder, exercise library
│   └── widgets/
│       ├── fancy.dart            # Shared gradient style (colours, buttons, cards)
│       ├── sections.dart         # Reusable lists (payments, plans, progress…)
│       └── exercise_demo.dart    # Animated exercise demos + form tips
├── android/app/                  # Android settings (internet permission, app id, name)
└── test/
```

## Highlights

- **Workout timer** (`workout_session_screen.dart`): session stopwatch, set counter, rest countdown with +15 s / skip, countdown for timed exercises (the trainer writes `45s` or `10 min` as the reps), and vibration/click alerts. Finished sessions are saved with `POST /api/workout-sessions`.
- **Animated exercise demos** (`exercise_demo.dart`): 12 exercises drawn with `CustomPainter` (no images), moving between key positions, with equipment, form tips and the trainer's notes.
- **Online server wake-up**: the free server sleeps when unused; the app waits up to 75 s and shows *"Waking up the gym server…"*.

## Build & run

```bash
flutter pub get
flutter run                     # emulator / connected phone (local server)
flutter build apk --release --target-platform android-arm64 \
  --dart-define=API_URL=https://gym-api-jz9k.onrender.com/api
```

If the `android/` folder is incomplete on a new computer, run `flutter create --platforms android .` once (it keeps `lib/`), then put back `android/app/src/main/AndroidManifest.xml` from this repo (it has the internet permission).

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auth.dart';
import 'screens/admin/admin_shell.dart';
import 'screens/login_screen.dart';
import 'screens/member/member_shell.dart';
import 'screens/trainer/trainer_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(ChangeNotifierProvider(create: (_) => AuthProvider()..init(), child: const GymApp()));
}

class GymApp extends StatelessWidget {
  const GymApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gym Manager',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1E3A8A),
        useMaterial3: true,
        cardTheme: const CardThemeData(margin: EdgeInsets.symmetric(vertical: 4), elevation: 0.5),
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
      ),
      home: const RoleRouter(),
    );
  }
}

/// Shows the right home screen for the logged-in user's role (FR-02).
class RoleRouter extends StatelessWidget {
  const RoleRouter({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.ready) {
      return const Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Connecting to the gym server...', style: TextStyle(fontWeight: FontWeight.w600)),
            SizedBox(height: 4),
            Text('If it was asleep, this can take up to a minute.', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ]),
        ),
      );
    }
    if (!auth.isLoggedIn) return const LoginScreen();
    switch (auth.role) {
      case 'admin':
        return const AdminShell(key: ValueKey('admin'));
      case 'trainer':
        return const TrainerShell(key: ValueKey('trainer'));
      case 'member':
        return const MemberShell(key: ValueKey('member'));
      default:
        return const LoginScreen();
    }
  }
}

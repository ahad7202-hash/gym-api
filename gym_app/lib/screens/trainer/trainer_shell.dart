import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth.dart';
import '../admin/admin_screens.dart';
import '../admin/attendance_screen.dart';
import '../common_screens.dart';
import '../exercises_screen.dart';
import '../members_list.dart';

/// Trainer home: assigned members, their attendance, exercise library, notifications, profile.
class TrainerShell extends StatefulWidget {
  const TrainerShell({super.key});

  @override
  State<TrainerShell> createState() => _TrainerShellState();
}

class _TrainerShellState extends State<TrainerShell> {
  int _index = 0;
  static const _titles = ['My members', 'Attendance', 'Exercises', 'Notifications', 'Profile'];

  @override
  Widget build(BuildContext context) {
    final name = context.watch<AuthProvider>().name;
    final pages = [
      const MembersList(canAdd: false),
      const AttendanceScreen(readOnly: true),
      const ExercisesScreen(embedded: true),
      const NotificationsScreen(embedded: true),
      const ProfileScreen(embedded: true),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_index == 0 ? 'Hi, ${name.split(' ').first}' : _titles[_index]),
        actions: [
          IconButton(
            tooltip: 'Message my members',
            icon: const Icon(Icons.campaign_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AnnounceScreen(trainerMode: true))),
          ),
        ],
      ),
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Members'),
          NavigationDestination(icon: Icon(Icons.how_to_reg_outlined), selectedIcon: Icon(Icons.how_to_reg), label: 'Attendance'),
          NavigationDestination(icon: Icon(Icons.list_alt), label: 'Exercises'),
          NavigationDestination(icon: Icon(Icons.notifications_outlined), selectedIcon: Icon(Icons.notifications), label: 'Alerts'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

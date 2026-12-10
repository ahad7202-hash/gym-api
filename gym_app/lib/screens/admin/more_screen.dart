import 'package:flutter/material.dart';

import '../common_screens.dart';
import '../exercises_screen.dart';
import 'admin_screens.dart';
import 'reports_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void go(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    Widget tile(IconData icon, String title, String sub, Widget page) => Card(
          child: ListTile(leading: Icon(icon), title: Text(title), subtitle: Text(sub), trailing: const Icon(Icons.chevron_right), onTap: () => go(page)),
        );
    return ListView(padding: const EdgeInsets.all(12), children: [
      tile(Icons.bar_chart, 'Reports', 'Monthly income, expenses, attendance, memberships', const ReportsScreen()),
      tile(Icons.sports, 'Trainers', 'Profiles and assigned members', const TrainersScreen()),
      tile(Icons.card_membership, 'Membership plans', 'Plans, duration and price', const PlansScreen()),
      tile(Icons.receipt, 'Expenses', 'Rent, salaries, equipment, bills', const ExpensesScreen()),
      tile(Icons.list_alt, 'Exercise library', 'Exercises used in workout plans', const ExercisesScreen()),
      tile(Icons.campaign, 'Send announcement', 'Notify members and/or trainers', const AnnounceScreen()),
      tile(Icons.notifications, 'Notifications', 'Your notifications', const NotificationsScreen()),
      tile(Icons.person, 'My profile', 'Name, password, log out', const ProfileScreen()),
    ]);
  }
}

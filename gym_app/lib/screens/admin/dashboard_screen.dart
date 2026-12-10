import 'package:flutter/material.dart';

import '../../api.dart';
import '../../utils.dart';
import '../../widgets/sections.dart';
import '../member_detail_screen.dart';

class DashboardScreen extends StatelessWidget {
  final void Function(int tab) onOpenTab;
  const DashboardScreen({super.key, required this.onOpenTab});

  @override
  Widget build(BuildContext context) {
    return AsyncView<Map>(
      load: () async => Map.from(await Api.get('/reports/dashboard')),
      builder: (context, d, reload) {
        final revenue = (d['revenue_by_month'] as List?) ?? [];
        final expiring = (d['expiring_soon'] as List?) ?? [];
        final cards = [
          StatCard(title: 'Total members', value: '${d['total_members']}', icon: Icons.people, color: Colors.blue, onTap: () => onOpenTab(1)),
          StatCard(title: 'Active memberships', value: '${d['active_memberships']}', icon: Icons.verified, color: Colors.green, onTap: () => onOpenTab(1)),
          StatCard(title: 'Revenue this month', value: money(d['revenue_this_month']), icon: Icons.trending_up, color: Colors.teal, onTap: () => onOpenTab(2)),
          StatCard(title: 'Total due', value: money(d['total_due']), icon: Icons.warning_amber, color: Colors.orange, onTap: () => onOpenTab(2)),
          StatCard(title: 'Check-ins today', value: '${d['checkins_today']}', icon: Icons.login, color: Colors.purple, onTap: () => onOpenTab(3)),
          StatCard(title: 'In gym now', value: '${d['in_gym_now']}', icon: Icons.directions_run, color: Colors.indigo, onTap: () => onOpenTab(3)),
          StatCard(title: 'Expenses this month', value: money(d['expenses_this_month']), icon: Icons.trending_down, color: Colors.red),
          StatCard(title: 'Trainers', value: '${d['total_trainers']}', icon: Icons.sports, color: Colors.brown),
        ];
        return ListView(padding: const EdgeInsets.all(12), children: [
          GridView.count(
            crossAxisCount: MediaQuery.of(context).size.width > 700 ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.45,
            mainAxisSpacing: 4,
            crossAxisSpacing: 8,
            children: cards,
          ),
          const SectionTitle('Revenue - last 6 months'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SimpleBarChart(
                values: revenue.map((r) => toNum(r['total']).toDouble()).toList(),
                labels: revenue.map((r) => '${r['month']}'.substring(5)).toList(),
                format: (v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toStringAsFixed(0),
              ),
            ),
          ),
          SectionTitle('Expiring in 7 days (${expiring.length})'),
          if (expiring.isEmpty) const Card(child: ListTile(title: Text('No memberships expiring this week'))),
          for (final e in expiring)
            Card(
              child: ListTile(
                leading: const Icon(Icons.alarm, color: Colors.orange),
                title: Text('${e['name']}'),
                subtitle: Text('${e['plan_name']} • ends ${fmtDate(e['end_date'])}'),
                trailing: Text('${e['days_left']} d', style: const TextStyle(fontWeight: FontWeight.bold)),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => MemberDetailScreen(memberId: e['member_id'])));
                  reload();
                },
              ),
            ),
        ]);
      },
    );
  }
}

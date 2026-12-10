import 'package:flutter/material.dart';

import '../../api.dart';
import '../../utils.dart';
import '../../widgets/sections.dart';

/// FR-11: monthly income, expenses, attendance and membership reports.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _month = thisMonth();
  final _key = GlobalKey<AsyncViewState<Map>>();

  void _shift(int months) {
    final d = DateTime.parse('$_month-01');
    setState(() => _month = DateTime(d.year, d.month + months, 1).toIso8601String().substring(0, 7));
    _key.currentState?.reload();
  }

  Widget _kv(String k, String v, {Color? color, bool bold = false}) => ListTile(
        dense: true,
        title: Text(k),
        trailing: Text(v, style: TextStyle(color: color, fontWeight: bold ? FontWeight.bold : FontWeight.w500, fontSize: bold ? 16 : 14)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Monthly reports')),
      body: Column(children: [
        Row(children: [
          IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(child: Text(_month, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
          IconButton(onPressed: _month == thisMonth() ? null : () => _shift(1), icon: const Icon(Icons.chevron_right)),
        ]),
        Expanded(
          child: AsyncView<Map>(
            key: _key,
            load: () async => Map.from(await Api.get('/reports/monthly', {'month': _month})),
            builder: (context, r, reload) {
              final inc = r['income'] as Map;
              final exp = r['expenses'] as Map;
              final att = r['attendance'] as Map;
              final ms = r['memberships'] as Map;
              final profit = toNum(r['profit']);
              final daily = (att['daily'] as List?) ?? [];
              return ListView(padding: const EdgeInsets.all(12), children: [
                Row(children: [
                  Expanded(child: StatCard(title: 'Income', value: money(inc['total']), icon: Icons.trending_up, color: Colors.green)),
                  const SizedBox(width: 8),
                  Expanded(child: StatCard(title: 'Expenses', value: money(exp['total']), icon: Icons.trending_down, color: Colors.red)),
                  const SizedBox(width: 8),
                  Expanded(child: StatCard(title: profit >= 0 ? 'Profit' : 'Loss', value: money(profit), icon: Icons.account_balance_wallet, color: profit >= 0 ? Colors.teal : Colors.deepOrange)),
                ]),
                const SectionTitle('Income report'),
                Card(
                  child: Column(children: [
                    _kv('Payments received', '${inc['count']}'),
                    for (final m in inc['by_method'] as List) _kv('  ${cap('${m['method']}')} (${m['count']})', money(m['total'])),
                    _kv('Total income', money(inc['total']), bold: true, color: Colors.green.shade700),
                  ]),
                ),
                const SectionTitle('Expense report'),
                Card(
                  child: Column(children: [
                    if ((exp['by_category'] as List).isEmpty) const ListTile(dense: true, title: Text('No expenses')),
                    for (final c in exp['by_category'] as List) _kv(cap('${c['category']}'), money(c['total'])),
                    _kv('Total expenses', money(exp['total']), bold: true, color: Colors.red.shade700),
                  ]),
                ),
                const SectionTitle('Attendance report'),
                Card(
                  child: Column(children: [
                    _kv('Total visits', '${att['visits']}'),
                    _kv('Different members', '${att['unique_members']}'),
                    _kv('Average workout time', att['avg_minutes'] == null ? '-' : '${att['avg_minutes']} min'),
                    if (daily.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: SimpleBarChart(
                          values: daily.map((d) => toNum(d['visits']).toDouble()).toList(),
                          labels: daily.map((d) => fmtDate(d['day']).substring(8)).toList(),
                        ),
                      ),
                  ]),
                ),
                const SectionTitle('Membership report'),
                Card(
                  child: Column(children: [
                    _kv('New members joined', '${ms['new_members']}'),
                    _kv('Memberships sold', '${ms['new']}'),
                    _kv('Value of memberships sold', money(ms['value'])),
                    _kv('Memberships that ended', '${ms['expired']}'),
                    for (final p in ms['by_plan'] as List) _kv('  ${p['plan_name']}', '${p['count']}'),
                  ]),
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

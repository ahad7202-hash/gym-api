import 'package:flutter/material.dart';

import '../utils.dart';
import 'exercise_demo.dart';

/// Membership status card used on member detail and member home.
class MembershipCard extends StatelessWidget {
  final Map membership; // { status, current, upcoming, total_due }
  const MembershipCard(this.membership, {super.key});

  @override
  Widget build(BuildContext context) {
    final status = '${membership['status'] ?? 'none'}';
    final cur = membership['current'] as Map?;
    final upcoming = (membership['upcoming'] as List?) ?? [];
    final due = toNum(membership['total_due']);
    final c = statusColor(status);
    return Card(
      color: c.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.card_membership, color: c),
            const SizedBox(width: 8),
            const Expanded(child: Text('Membership', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
            StatusChip(status, label: status == 'none' ? 'No membership' : null),
          ]),
          const SizedBox(height: 12),
          if (cur != null) ...[
            Text('${cur['plan_name']} plan', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('${fmtDate(cur['start_date'])}  →  ${fmtDate(cur['end_date'])}'),
            const SizedBox(height: 8),
            if (status == 'active') ...[
              LinearProgressIndicator(
                value: (1 - toNum(cur['days_left']) / 365).clamp(0.0, 1.0).toDouble(),
                color: toNum(cur['days_left']) <= 7 ? Colors.orange : c,
                backgroundColor: c.withValues(alpha: 0.15),
              ),
              const SizedBox(height: 6),
              Text('${cur['days_left']} day(s) left',
                  style: TextStyle(fontWeight: FontWeight.bold, color: toNum(cur['days_left']) <= 7 ? Colors.orange.shade800 : null)),
            ],
            if (status == 'frozen') const Text('Paused - check-in is not allowed until it is resumed.'),
          ] else if (status == 'expired')
            const Text('Membership has expired. Renew to use the gym again.')
          else if (status == 'none')
            const Text('No membership yet.'),
          for (final u in upcoming)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Next: ${u['plan_name']} from ${fmtDate(u['start_date'])} to ${fmtDate(u['end_date'])}',
                  style: const TextStyle(color: Colors.blue)),
            ),
          if (due > 0) ...[
            const Divider(height: 24),
            Row(children: [
              const Icon(Icons.warning_amber, color: Colors.orange),
              const SizedBox(width: 6),
              Text('Due: ${money(due)}', style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.bold)),
            ]),
          ],
        ]),
      ),
    );
  }
}

class PaymentsList extends StatelessWidget {
  final List payments;
  const PaymentsList(this.payments, {super.key});

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) return const EmptyView('No payments yet', icon: Icons.payments_outlined);
    final total = payments.fold<num>(0, (s, p) => s + toNum(p['amount']));
    return Column(children: [
      Card(child: ListTile(leading: const Icon(Icons.summarize), title: const Text('Total paid'), trailing: Text(money(total), style: const TextStyle(fontWeight: FontWeight.bold)))),
      for (final p in payments)
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.receipt_long, size: 20)),
            title: Text(money(p['amount']), style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${p['plan_name'] ?? ''} • ${cap('${p['method']}')}\n${p['receipt_no'] ?? ''}'),
            isThreeLine: true,
            trailing: Text(fmtDate(p['paid_at'])),
          ),
        ),
    ]);
  }
}

class AttendanceList extends StatelessWidget {
  final List records;
  const AttendanceList(this.records, {super.key});

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) return const EmptyView('No visits yet', icon: Icons.event_busy);
    return Column(children: [
      for (final a in records)
        Card(
          child: ListTile(
            dense: true,
            leading: Icon(a['check_out'] == null ? Icons.login : Icons.check_circle, color: a['check_out'] == null ? Colors.green : Colors.grey),
            title: Text(fmtDate(a['check_in'])),
            subtitle: Text('In ${fmtTime(a['check_in'])}  •  Out ${a['check_out'] == null ? 'still in gym' : fmtTime(a['check_out'])}'),
            trailing: a['minutes'] != null ? Text('${a['minutes']} min') : null,
          ),
        ),
    ]);
  }
}

class WorkoutPlansView extends StatelessWidget {
  final List plans;
  final void Function(Map plan)? onEdit;
  final void Function(Map plan)? onDelete;
  /// Member app: start the timer for one day of a plan.
  final void Function(Map plan, int day, List exercises)? onStart;
  const WorkoutPlansView(this.plans, {super.key, this.onEdit, this.onDelete, this.onStart});

  @override
  Widget build(BuildContext context) {
    if (plans.isEmpty) return const EmptyView('No workout plans yet', icon: Icons.fitness_center);
    return Column(children: [
      for (final p in plans)
        Card(
          child: ExpansionTile(
            initiallyExpanded: plans.first == p,
            leading: const Icon(Icons.fitness_center),
            title: Text('${p['title']}', style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text([
              if (p['goal'] != null) 'Goal: ${p['goal']}',
              if (p['trainer_name'] != null) 'By ${p['trainer_name']}',
              if (p['start_date'] != null) '${fmtDate(p['start_date'])} → ${fmtDate(p['end_date'])}',
            ].join('\n')),
            children: [
              for (var day = 1; day <= 7; day++)
                if ((p['exercises'] as List? ?? []).any((e) => e['day_of_week'] == day)) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, onStart == null ? 16 : 8, 4),
                    child: Row(children: [
                      Expanded(child: Text(weekdays[day], style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary))),
                      if (onStart != null)
                        FilledButton.icon(
                          onPressed: () => onStart!(p, day, (p['exercises'] as List).where((e) => e['day_of_week'] == day).toList()),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Start', style: TextStyle(fontWeight: FontWeight.w700)),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFFF3D77),
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                    ]),
                  ),
                  for (final e in (p['exercises'] as List).where((e) => e['day_of_week'] == day))
                    ListTile(
                      dense: true,
                      onTap: () => showExerciseGuide(context, e as Map),
                      leading: const Icon(Icons.play_circle_outline, color: Color(0xFFFF3D77)),
                      title: Text('${e['exercise_name']}'),
                      subtitle: Text('${e['muscle_group'] ?? ''}${e['notes'] != null ? ' • ${e['notes']}' : ''}'),
                      trailing: Text('${e['sets']} × ${e['reps']}\nrest ${e['rest_seconds']}s', textAlign: TextAlign.right),
                    ),
                ],
              if (onEdit != null || onDelete != null)
                OverflowBar(alignment: MainAxisAlignment.end, children: [
                  if (onDelete != null) TextButton.icon(onPressed: () => onDelete!(p), icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
                  if (onEdit != null) TextButton.icon(onPressed: () => onEdit!(p), icon: const Icon(Icons.edit), label: const Text('Edit')),
                ]),
            ],
          ),
        ),
    ]);
  }
}

class ProgressView extends StatelessWidget {
  final List records;
  final void Function(Map record)? onDelete;
  const ProgressView(this.records, {super.key, this.onDelete});

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) return const EmptyView('No progress records yet', icon: Icons.monitor_weight_outlined);
    final withWeight = records.where((r) => r['weight'] != null).toList().reversed.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (withWeight.length >= 2)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Weight trend (kg)', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              SimpleBarChart(
                values: withWeight.map((r) => toNum(r['weight']).toDouble()).toList(),
                labels: withWeight.map((r) => fmtDate(r['record_date']).substring(5)).toList(),
                relative: true,
              ),
            ]),
          ),
        ),
      for (final r in records)
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.monitor_weight, size: 20)),
            title: Text([
              if (r['weight'] != null) '${r['weight']} kg',
              if (r['bmi'] != null) 'BMI ${r['bmi']}',
              if (r['body_fat'] != null) 'Fat ${r['body_fat']}%',
            ].join('  •  ')),
            subtitle: Text('${fmtDate(r['record_date'])}${r['notes'] != null ? '\n${r['notes']}' : ''}'),
            isThreeLine: r['notes'] != null,
            trailing: onDelete == null ? null : IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => onDelete!(r)),
          ),
        ),
    ]);
  }
}

/// Minimal bar chart without extra packages.
class SimpleBarChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final bool relative; // scale from min value instead of 0 (for weight)
  final String Function(double)? format;
  const SimpleBarChart({super.key, required this.values, required this.labels, this.relative = false, this.format});

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox.shrink();
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final minV = relative ? values.reduce((a, b) => a < b ? a : b) * 0.97 : 0.0;
    final range = (maxV - minV) == 0 ? 1.0 : (maxV - minV);
    final color = Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                FittedBox(child: Text(format != null ? format!(values[i]) : values[i].toStringAsFixed(values[i] % 1 == 0 ? 0 : 1), style: const TextStyle(fontSize: 10))),
                const SizedBox(height: 2),
                Container(
                  height: 4 + 100 * ((values[i] - minV) / range).clamp(0.0, 1.0),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.75), borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                ),
                const SizedBox(height: 4),
                FittedBox(child: Text(labels[i], style: const TextStyle(fontSize: 10))),
              ]),
            ),
          ),
      ]),
    );
  }
}

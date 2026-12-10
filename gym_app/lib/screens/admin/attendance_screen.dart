import 'package:flutter/material.dart';

import '../../api.dart';
import '../../utils.dart';
import 'dialogs.dart';

/// FR-08: daily check-in / check-out. Admin can check members in/out;
/// a trainer (readOnly) sees their assigned members' visits.
class AttendanceScreen extends StatefulWidget {
  final bool readOnly;
  const AttendanceScreen({super.key, this.readOnly = false});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  String _date = todayStr();
  final _key = GlobalKey<AsyncViewState<List>>();

  Future<void> _checkIn() async {
    final m = await pickMember(context, title: 'Check in member');
    if (m == null || !mounted) return;
    if (await runAction(context, () => Api.post('/attendance/check-in', {'member_id': m['id']}), success: '${m['name']} checked in')) {
      setState(() => _date = todayStr());
      _key.currentState?.reload();
    }
  }

  Future<void> _checkOut(Map a) async {
    if (await runAction(context, () => Api.post('/attendance/check-out', {'member_id': a['member_id']}), success: '${a['name']} checked out')) {
      _key.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isToday = _date == todayStr();
    return Scaffold(
      floatingActionButton: widget.readOnly
          ? null
          : FloatingActionButton.extended(onPressed: _checkIn, icon: const Icon(Icons.login), label: const Text('Check in')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(children: [
            IconButton(
              onPressed: () {
                setState(() => _date = DateTime.parse(_date).subtract(const Duration(days: 1)).toIso8601String().substring(0, 10));
                _key.currentState?.reload();
              },
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton.icon(
                onPressed: () async {
                  final d = await pickDate(context, initial: _date);
                  if (d != null) {
                    setState(() => _date = d);
                    _key.currentState?.reload();
                  }
                },
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text(isToday ? 'Today ($_date)' : _date),
              ),
            ),
            IconButton(
              onPressed: isToday
                  ? null
                  : () {
                      setState(() => _date = DateTime.parse(_date).add(const Duration(days: 1)).toIso8601String().substring(0, 10));
                      _key.currentState?.reload();
                    },
              icon: const Icon(Icons.chevron_right),
            ),
          ]),
        ),
        Expanded(
          child: AsyncView<List>(
            key: _key,
            load: () async => List.from(await Api.get('/attendance', {'date': _date})),
            builder: (context, list, reload) {
              final inGym = list.where((a) => a['check_out'] == null).length;
              return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 88), children: [
                Row(children: [
                  Expanded(child: StatCard(title: 'Visits', value: '${list.length}', icon: Icons.how_to_reg, color: Colors.purple)),
                  const SizedBox(width: 8),
                  Expanded(child: StatCard(title: 'Still in gym', value: '$inGym', icon: Icons.directions_run, color: Colors.green)),
                ]),
                if (list.isEmpty) const EmptyView('No check-ins on this day', icon: Icons.event_busy),
                for (final a in list)
                  Card(
                    child: ListTile(
                      leading: Icon(a['check_out'] == null ? Icons.circle : Icons.check_circle, color: a['check_out'] == null ? Colors.green : Colors.grey, size: 18),
                      title: Text('${a['name']}'),
                      subtitle: Text('In ${fmtTime(a['check_in'])}  •  Out ${a['check_out'] == null ? '-' : fmtTime(a['check_out'])}  •  ${a['minutes']} min'),
                      trailing: (a['check_out'] == null && !widget.readOnly)
                          ? OutlinedButton(onPressed: () => _checkOut(a), child: const Text('Check out'))
                          : null,
                    ),
                  ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api.dart';
import '../auth.dart';
import '../utils.dart';
import '../widgets/sections.dart';
import 'admin/dialogs.dart';
import 'admin/member_form_screen.dart';
import 'workout_builder_screen.dart';

/// One member's full profile. Used by Admin (all actions) and Trainer (workouts + progress).
class MemberDetailScreen extends StatefulWidget {
  final int memberId;
  const MemberDetailScreen({super.key, required this.memberId});

  @override
  State<MemberDetailScreen> createState() => _MemberDetailScreenState();
}

class _MemberDetailScreenState extends State<MemberDetailScreen> {
  int _version = 0; // bump to reload every tab
  Map? _member;

  int get id => widget.memberId;
  void _refresh() => setState(() => _version++);

  // ---------- Actions ----------

  Future<void> _checkInOut(bool checkedIn) async {
    final ok = await runAction(
      context,
      () => Api.post(checkedIn ? '/attendance/check-out' : '/attendance/check-in', {'member_id': id}),
      success: checkedIn ? 'Checked out' : 'Checked in',
    );
    if (ok) _refresh();
  }

  Future<void> _assignTrainer() async {
    List trainers;
    try {
      trainers = await Api.get('/trainers');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
      return;
    }
    if (!mounted) return;
    final picked = await showDialog<Object>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Assign trainer'), children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'none'), child: const Text('No trainer')),
        for (final t in trainers)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, t['id']),
            child: Text('${t['name']} • ${t['specialization'] ?? ''} (${t['member_count']} members)'),
          ),
      ]),
    );
    if (picked == null || !mounted) return;
    final ok = await runAction(context, () => Api.put('/members/$id/trainer', {'trainer_id': picked == 'none' ? null : picked}), success: 'Trainer updated');
    if (ok) _refresh();
  }

  Future<void> _edit() async {
    if (_member == null) return;
    final r = await Navigator.push(context, MaterialPageRoute(builder: (_) => MemberFormScreen(member: _member)));
    if (r != null) _refresh();
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Remove member', 'Remove ${_member?['name']}? Their login is disabled but payment history is kept.', ok: 'Remove')) return;
    if (!mounted) return;
    final ok = await runAction(context, () => Api.delete('/members/$id'), success: 'Member removed');
    if (ok && mounted) Navigator.pop(context);
  }

  Future<void> _addProgress() async {
    final w = TextEditingController();
    final h = TextEditingController();
    final f = TextEditingController();
    final n = TextEditingController();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add progress'),
        content: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(controller: w, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Weight (kg)'), validator: (v) => numberValidator(v, required: false)),
              const SizedBox(height: 10),
              TextFormField(controller: h, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Height (cm)'), validator: (v) => numberValidator(v, required: false)),
              const SizedBox(height: 10),
              TextFormField(controller: f, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Body fat (%)'), validator: (v) => numberValidator(v, required: false)),
              const SizedBox(height: 10),
              TextFormField(controller: n, decoration: const InputDecoration(labelText: 'Notes')),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(c, true) : null, child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final saved = await runAction(
      context,
      () => Api.post('/progress', {
        'member_id': id,
        'weight': num.tryParse(w.text),
        'height': num.tryParse(h.text),
        'body_fat': num.tryParse(f.text),
        'notes': n.text.trim().isEmpty ? null : n.text.trim(),
      }),
      success: 'Progress saved',
    );
    if (saved) _refresh();
  }

  Future<void> _workout([Map? plan]) async {
    final r = await Navigator.push(context, MaterialPageRoute(builder: (_) => WorkoutBuilderScreen(memberId: id, plan: plan)));
    if (r == true) _refresh();
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.read<AuthProvider>().role == 'admin';
    final tabs = <(String, Widget)>[
      ('Overview', _overview(isAdmin)),
      if (isAdmin) ('Membership', _memberships()),
      if (isAdmin) ('Payments', _list('/members/$id/payments', (l) => PaymentsList(l))),
      ('Attendance', _list('/members/$id/attendance', (l) => AttendanceList(l))),
      ('Workouts', _list('/members/$id/workouts', (l) => WorkoutPlansView(l, onEdit: _workout, onDelete: _deleteWorkout))),
      ('Progress', _list('/members/$id/progress', (l) => ProgressView(l, onDelete: _deleteProgress))),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${_member?['name'] ?? 'Member'}'),
          actions: [
            if (isAdmin)
              PopupMenuButton<String>(
                onSelected: (v) => switch (v) { 'edit' => _edit(), 'trainer' => _assignTrainer(), 'delete' => _delete(), _ => null },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit), title: Text('Edit'))),
                  PopupMenuItem(value: 'trainer', child: ListTile(leading: Icon(Icons.sports), title: Text('Assign trainer'))),
                  PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: Colors.red), title: Text('Remove'))),
                ],
              ),
          ],
          bottom: TabBar(isScrollable: true, tabs: [for (final t in tabs) Tab(text: t.$1)]),
        ),
        floatingActionButton: isAdmin
            ? null
            : FloatingActionButton.extended(onPressed: () => _workout(), icon: const Icon(Icons.add), label: const Text('Workout plan')),
        body: TabBarView(children: [for (final t in tabs) t.$2]),
      ),
    );
  }

  Future<void> _deleteWorkout(Map p) async {
    if (!await confirm(context, 'Delete plan', 'Delete "${p['title']}"?', ok: 'Delete') || !mounted) return;
    if (await runAction(context, () => Api.delete('/workouts/${p['id']}'), success: 'Plan deleted')) _refresh();
  }

  Future<void> _deleteProgress(Map r) async {
    if (!await confirm(context, 'Delete record', 'Delete this progress record?', ok: 'Delete') || !mounted) return;
    if (await runAction(context, () => Api.delete('/progress/${r['id']}'), success: 'Record deleted')) _refresh();
  }

  Widget _list(String path, Widget Function(List list) view) => AsyncView<List>(
        key: ValueKey('$path$_version'),
        load: () async => List.from(await Api.get(path)),
        builder: (context, list, reload) => ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 88), children: [view(list)]),
      );

  Widget _overview(bool isAdmin) => AsyncView<Map>(
        key: ValueKey('overview$_version'),
        load: () async {
          final m = Map.from(await Api.get('/members/$id'));
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _member?['name'] != m['name']) setState(() => _member = m);
          });
          _member = m;
          return m;
        },
        builder: (context, m, reload) {
          final ms = m['membership'] as Map;
          final cur = ms['current'] as Map?;
          final checkedIn = toNum(m['attendance']?['checked_in_now']) > 0;
          final hasRunning = cur != null || (ms['upcoming'] as List).isNotEmpty;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Card(
              child: ListTile(
                leading: CircleAvatar(radius: 24, child: Text('${m['name']}'[0].toUpperCase())),
                title: Text('${m['name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('${m['email']}\n${m['phone'] ?? ''}'),
                isThreeLine: true,
                trailing: checkedIn ? const StatusChip('active', label: 'In gym') : null,
              ),
            ),
            MembershipCard(ms),
            if (isAdmin) ...[
              const SectionTitle('Actions'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: () async {
                    if (await showAssignPlanDialog(context, memberId: id, renew: hasRunning)) _refresh();
                  },
                  icon: Icon(hasRunning ? Icons.autorenew : Icons.add_card),
                  label: Text(hasRunning ? 'Renew' : 'Assign plan'),
                ),
                if (cur != null && toNum(cur['total_amount']) - toNum(cur['paid']) > 0)
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      if (await showPaymentDialog(context, membershipId: cur['id'], due: toNum(cur['total_amount']) - toNum(cur['paid']))) _refresh();
                    },
                    icon: const Icon(Icons.payments),
                    label: const Text('Take payment'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _checkInOut(checkedIn),
                  icon: Icon(checkedIn ? Icons.logout : Icons.login),
                  label: Text(checkedIn ? 'Check out' : 'Check in'),
                ),
                OutlinedButton.icon(onPressed: _assignTrainer, icon: const Icon(Icons.sports), label: const Text('Trainer')),
              ]),
            ] else ...[
              const SectionTitle('Trainer actions'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(onPressed: () => _workout(), icon: const Icon(Icons.fitness_center), label: const Text('New workout plan')),
                FilledButton.tonalIcon(onPressed: _addProgress, icon: const Icon(Icons.monitor_weight), label: const Text('Add progress')),
              ]),
            ],
            const SectionTitle('Details'),
            Card(
              child: Column(children: [
                _row('Trainer', m['trainer_name'] ?? 'Not assigned'),
                _row('Gender', cap('${m['gender'] ?? '-'}')),
                _row('Date of birth', fmtDate(m['dob'])),
                _row('Joined', fmtDate(m['join_date'])),
                _row('Address', m['address'] ?? '-'),
                _row('Emergency contact', m['emergency_contact'] ?? '-'),
                _row('Visits this month', '${m['attendance']?['visits_this_month'] ?? 0}'),
              ]),
            ),
            if (isAdmin) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: _addProgress, icon: const Icon(Icons.monitor_weight), label: const Text('Add progress record')),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: () => _workout(), icon: const Icon(Icons.fitness_center), label: const Text('New workout plan')),
            ],
          ]);
        },
      );

  Widget _row(String label, dynamic value) => ListTile(
        dense: true,
        title: Text(label, style: const TextStyle(color: Colors.grey)),
        trailing: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 200), child: Text('$value', textAlign: TextAlign.right)),
      );

  Widget _memberships() => AsyncView<List>(
        key: ValueKey('ms$_version'),
        load: () async => List.from(await Api.get('/members/$id/memberships')),
        builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(12), children: [
          if (list.isEmpty) const EmptyView('No memberships yet', icon: Icons.card_membership),
          for (final ms in list)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${ms['plan_name']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                    StatusChip('${ms['status']}'),
                  ]),
                  const SizedBox(height: 4),
                  Text('${fmtDate(ms['start_date'])} → ${fmtDate(ms['end_date'])}'),
                  const SizedBox(height: 4),
                  Text('Total ${money(ms['total_amount'])}${toNum(ms['discount']) > 0 ? ' (discount ${money(ms['discount'])})' : ''}  •  Paid ${money(ms['paid'])}'),
                  if (toNum(ms['due']) > 0) Text('Due ${money(ms['due'])}', style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.bold)),
                  OverflowBar(alignment: MainAxisAlignment.end, children: [
                    if (toNum(ms['due']) > 0 && ms['status'] != 'cancelled')
                      TextButton(
                        onPressed: () async {
                          if (await showPaymentDialog(context, membershipId: ms['id'], due: toNum(ms['due']))) _refresh();
                        },
                        child: const Text('Take payment'),
                      ),
                    if (ms['status'] == 'active') TextButton(onPressed: () => _msAction(ms, 'freeze', 'Freeze'), child: const Text('Freeze')),
                    if (ms['status'] == 'frozen') TextButton(onPressed: () => _msAction(ms, 'unfreeze', 'Resume'), child: const Text('Resume')),
                    if (['active', 'pending', 'frozen'].contains(ms['status']))
                      TextButton(onPressed: () => _msAction(ms, 'cancel', 'Cancel'), child: const Text('Cancel', style: TextStyle(color: Colors.red))),
                  ]),
                ]),
              ),
            ),
        ]),
      );

  Future<void> _msAction(Map ms, String action, String label) async {
    final msg = switch (action) {
      'freeze' => 'Pause this membership? The member cannot check in while frozen. The days are added back when resumed.',
      'unfreeze' => 'Resume this membership? The end date moves forward by the days it was frozen.',
      _ => 'Cancel this membership? This cannot be undone.',
    };
    if (!await confirm(context, '$label membership', msg, ok: label) || !mounted) return;
    if (await runAction(context, () => Api.put('/memberships/${ms['id']}/$action'), success: 'Done')) _refresh();
  }
}

import 'package:flutter/material.dart';

import '../../api.dart';
import '../../utils.dart';
import '../member_detail_screen.dart';

// ======================= Trainers (FR-04) =======================

class TrainersScreen extends StatefulWidget {
  const TrainersScreen({super.key});

  @override
  State<TrainersScreen> createState() => _TrainersScreenState();
}

class _TrainersScreenState extends State<TrainersScreen> {
  final _key = GlobalKey<AsyncViewState<List>>();

  Future<void> _form([Map? t]) async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => TrainerFormScreen(trainer: t)));
    if (ok == true) _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Trainers')),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _form(), icon: const Icon(Icons.person_add), label: const Text('Add trainer')),
      body: AsyncView<List>(
        key: _key,
        load: () async => List.from(await Api.get('/trainers')),
        builder: (context, list, reload) => ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 88), children: [
          if (list.isEmpty) const EmptyView('No trainers yet', icon: Icons.sports),
          for (final t in list)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text('${t['name']}'[0])),
                title: Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${t['specialization'] ?? ''}\n${t['phone'] ?? t['email']} • ${t['experience_years']} yrs'),
                isThreeLine: true,
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('${t['member_count']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                  const Text('members', style: TextStyle(fontSize: 11)),
                ]),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TrainerDetailScreen(trainerId: t['id']))).then((_) => reload()),
              ),
            ),
        ]),
      ),
    );
  }
}

class TrainerDetailScreen extends StatelessWidget {
  final int trainerId;
  const TrainerDetailScreen({super.key, required this.trainerId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Trainer')),
      body: AsyncView<Map>(
        load: () async => Map.from(await Api.get('/trainers/$trainerId')),
        builder: (context, t, reload) => ListView(padding: const EdgeInsets.all(12), children: [
          Card(
            child: ListTile(
              leading: CircleAvatar(radius: 24, child: Text('${t['name']}'[0])),
              title: Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${t['email']}\n${t['phone'] ?? ''}'),
              isThreeLine: true,
            ),
          ),
          Card(
            child: Column(children: [
              ListTile(dense: true, title: const Text('Specialization'), trailing: Text('${t['specialization'] ?? '-'}')),
              ListTile(dense: true, title: const Text('Experience'), trailing: Text('${t['experience_years']} years')),
              ListTile(dense: true, title: const Text('Salary'), trailing: Text(money(t['salary']))),
              if (t['bio'] != null) ListTile(dense: true, title: const Text('Bio'), subtitle: Text('${t['bio']}')),
            ]),
          ),
          Wrap(spacing: 8, children: [
            FilledButton.tonalIcon(
              onPressed: () async {
                final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => TrainerFormScreen(trainer: t)));
                if (ok == true) reload();
              },
              icon: const Icon(Icons.edit),
              label: const Text('Edit'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () async {
                if (!await confirm(context, 'Remove trainer', 'Disable ${t['name']}\'s login and unassign their members?', ok: 'Remove')) return;
                if (!context.mounted) return;
                if (await runAction(context, () => Api.delete('/trainers/$trainerId'), success: 'Trainer removed') && context.mounted) {
                  Navigator.pop(context);
                }
              },
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove'),
            ),
          ]),
          SectionTitle('Assigned members (${(t['members'] as List).length})'),
          if ((t['members'] as List).isEmpty) const Card(child: ListTile(title: Text('No members assigned. Assign from a member\'s page.'))),
          for (final m in t['members'] as List)
            Card(
              child: ListTile(
                title: Text('${m['name']}'),
                subtitle: Text('${m['phone'] ?? ''}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemberDetailScreen(memberId: m['id']))),
              ),
            ),
        ]),
      ),
    );
  }
}

class TrainerFormScreen extends StatefulWidget {
  final Map? trainer;
  const TrainerFormScreen({super.key, this.trainer});

  @override
  State<TrainerFormScreen> createState() => _TrainerFormScreenState();
}

class _TrainerFormScreenState extends State<TrainerFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.trainer?['name'] ?? '');
  late final _email = TextEditingController(text: widget.trainer?['email'] ?? '');
  late final _phone = TextEditingController(text: widget.trainer?['phone'] ?? '');
  late final _spec = TextEditingController(text: widget.trainer?['specialization'] ?? '');
  late final _exp = TextEditingController(text: '${widget.trainer?['experience_years'] ?? 0}');
  late final _salary = TextEditingController(text: '${widget.trainer?['salary'] ?? 0}');
  late final _bio = TextEditingController(text: widget.trainer?['bio'] ?? '');
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final body = {
      'name': _name.text.trim(),
      'email': _email.text.trim(),
      'phone': _phone.text.trim(),
      'specialization': _spec.text.trim(),
      'experience_years': int.tryParse(_exp.text) ?? 0,
      'salary': num.tryParse(_salary.text) ?? 0,
      'bio': _bio.text.trim(),
      if (_password.text.isNotEmpty) 'password': _password.text,
    };
    try {
      if (widget.trainer == null) {
        final r = await Api.post('/trainers', body);
        if (mounted && r['default_password'] != null) {
          await showDialog(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Trainer created'),
              content: Text('Login: ${_email.text.trim()}\nPassword: ${r['default_password']}'),
              actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
            ),
          );
        }
      } else {
        await Api.put('/trainers/${widget.trainer!['id']}', body);
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(title: Text(widget.trainer == null ? 'Add trainer' : 'Edit trainer')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Full name *'), validator: requiredValidator),
          gap,
          TextFormField(
            controller: _email,
            decoration: const InputDecoration(labelText: 'Email (login) *'),
            keyboardType: TextInputType.emailAddress,
            validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email',
          ),
          gap,
          TextFormField(controller: _phone, decoration: const InputDecoration(labelText: 'Phone'), keyboardType: TextInputType.phone),
          gap,
          TextFormField(
            controller: _password,
            obscureText: true,
            decoration: InputDecoration(labelText: widget.trainer == null ? 'Password (empty = trainer123)' : 'New password (leave empty to keep)'),
            validator: (v) => (v ?? '').isNotEmpty && v!.length < 6 ? 'At least 6 characters' : null,
          ),
          gap,
          TextFormField(controller: _spec, decoration: const InputDecoration(labelText: 'Specialization')),
          gap,
          Row(children: [
            Expanded(child: TextFormField(controller: _exp, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Experience (years)'), validator: numberValidator)),
            const SizedBox(width: 12),
            Expanded(child: TextFormField(controller: _salary, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Salary (৳)'), validator: numberValidator)),
          ]),
          gap,
          TextFormField(controller: _bio, maxLines: 3, decoration: const InputDecoration(labelText: 'Bio')),
          const SizedBox(height: 24),
          FilledButton(onPressed: _busy ? null : _save, style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), child: Text(_busy ? 'Saving...' : 'Save')),
        ]),
      ),
    );
  }
}

// ======================= Membership plans (FR-05) =======================

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  final _key = GlobalKey<AsyncViewState<List>>();

  Future<void> _edit([Map? p]) async {
    final name = TextEditingController(text: p?['name'] ?? '');
    final days = TextEditingController(text: '${p?['duration_days'] ?? 30}');
    final price = TextEditingController(text: '${p?['price'] ?? ''}');
    final desc = TextEditingController(text: p?['description'] ?? '');
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(p == null ? 'New plan' : 'Edit plan'),
        content: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Name (e.g. Monthly)'), validator: requiredValidator),
              const SizedBox(height: 10),
              TextFormField(
                controller: days,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Duration (days)'),
                validator: (v) => (int.tryParse(v ?? '') ?? 0) > 0 ? null : 'Whole number above 0',
              ),
              const SizedBox(height: 10),
              TextFormField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Price (৳)'), validator: numberValidator),
              const SizedBox(height: 10),
              TextFormField(controller: desc, decoration: const InputDecoration(labelText: 'Description')),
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
    final body = {'name': name.text.trim(), 'duration_days': int.parse(days.text), 'price': num.parse(price.text), 'description': desc.text.trim()};
    final saved = await runAction(context, () => p == null ? Api.post('/plans', body) : Api.put('/plans/${p['id']}', {...body, 'is_active': p['is_active'] == 1}),
        success: 'Plan saved');
    if (saved) _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Membership plans')),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('New plan')),
      body: AsyncView<List>(
        key: _key,
        load: () async => List.from(await Api.get('/plans', {'all': 1})),
        builder: (context, list, reload) => ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 88), children: [
          if (list.isEmpty) const EmptyView('No plans yet. Add Monthly, Quarterly...', icon: Icons.card_membership),
          for (final p in list)
            Card(
              child: ListTile(
                title: Text('${p['name']}', style: TextStyle(fontWeight: FontWeight.bold, color: p['is_active'] == 1 ? null : Colors.grey)),
                subtitle: Text('${p['duration_days']} days • ${p['active_members']} active member(s)${p['description'] != null ? '\n${p['description']}' : ''}'),
                isThreeLine: p['description'] != null,
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(money(p['price']), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'edit') return _edit(p);
                      final activate = v == 'activate';
                      final ok = await runAction(
                        context,
                        () => activate ? Api.put('/plans/${p['id']}', {...p, 'is_active': true}) : Api.delete('/plans/${p['id']}'),
                        success: activate ? 'Plan activated' : 'Plan deactivated',
                      );
                      if (ok) reload();
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Edit')),
                      if (p['is_active'] == 1) const PopupMenuItem(value: 'deactivate', child: Text('Deactivate')),
                      if (p['is_active'] != 1) const PopupMenuItem(value: 'activate', child: Text('Activate')),
                    ],
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

// ======================= Expenses (FR-13) =======================

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  String _month = thisMonth();
  final _key = GlobalKey<AsyncViewState<List>>();
  static const _categories = ['rent', 'salary', 'equipment', 'utilities', 'maintenance', 'marketing', 'other'];

  void _shift(int months) {
    final d = DateTime.parse('$_month-01');
    final n = DateTime(d.year, d.month + months, 1);
    setState(() => _month = n.toIso8601String().substring(0, 7));
    _key.currentState?.reload();
  }

  Future<void> _add() async {
    var category = 'rent';
    final amount = TextEditingController();
    final note = TextEditingController();
    var date = todayStr();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Add expense'),
          content: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [for (final x in _categories) DropdownMenuItem(value: x, child: Text(cap(x)))],
                onChanged: (v) => setS(() => category = v ?? 'other'),
              ),
              const SizedBox(height: 10),
              TextFormField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (৳)'), validator: numberValidator),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await pickDate(c, initial: date);
                  if (d != null) setS(() => date = d);
                },
                icon: const Icon(Icons.event),
                label: Text(date),
              ),
              const SizedBox(height: 10),
              TextFormField(controller: note, decoration: const InputDecoration(labelText: 'Note')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(c, true) : null, child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final saved = await runAction(
      context,
      () => Api.post('/expenses', {'category': category, 'amount': num.parse(amount.text), 'expense_date': date, 'note': note.text.trim()}),
      success: 'Expense added',
    );
    if (saved) {
      setState(() => _month = date.substring(0, 7));
      _key.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Expenses')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add expense')),
      body: Column(children: [
        Row(children: [
          IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(child: Text(_month, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
          IconButton(onPressed: _month == thisMonth() ? null : () => _shift(1), icon: const Icon(Icons.chevron_right)),
        ]),
        Expanded(
          child: AsyncView<List>(
            key: _key,
            load: () async => List.from(await Api.get('/expenses', {'month': _month})),
            builder: (context, list, reload) {
              final total = list.fold<num>(0, (s, e) => s + toNum(e['amount']));
              return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 88), children: [
                Card(child: ListTile(leading: const Icon(Icons.summarize), title: const Text('Total this month'), trailing: Text(money(total), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)))),
                if (list.isEmpty) const EmptyView('No expenses this month', icon: Icons.receipt),
                for (final e in list)
                  Card(
                    child: ListTile(
                      title: Text('${cap('${e['category']}')}  •  ${money(e['amount'])}'),
                      subtitle: Text('${fmtDate(e['expense_date'])}${e['note'] != null && '${e['note']}'.isNotEmpty ? ' • ${e['note']}' : ''}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (!await confirm(context, 'Delete expense', 'Delete this expense?', ok: 'Delete') || !context.mounted) return;
                          if (await runAction(context, () => Api.delete('/expenses/${e['id']}'), success: 'Deleted')) reload();
                        },
                      ),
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

// ======================= Announcements (FR-10) =======================

class AnnounceScreen extends StatefulWidget {
  final bool trainerMode; // trainer -> own members only
  const AnnounceScreen({super.key, this.trainerMode = false});

  @override
  State<AnnounceScreen> createState() => _AnnounceScreenState();
}

class _AnnounceScreenState extends State<AnnounceScreen> {
  final _title = TextEditingController();
  final _msg = TextEditingController();
  final _form = GlobalKey<FormState>();
  String _audience = 'all';
  bool _busy = false;

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final r = await Api.post('/notifications/announce', {'title': _title.text.trim(), 'message': _msg.text.trim(), 'audience': _audience});
      if (mounted) {
        showSnack(context, 'Sent to ${r['sent_to']} user(s)');
        Navigator.pop(context);
      }
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Send announcement')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (!widget.trainerMode) ...[
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'all', label: Text('Everyone')),
                ButtonSegment(value: 'members', label: Text('Members')),
                ButtonSegment(value: 'trainers', label: Text('Trainers')),
              ],
              selected: {_audience},
              onSelectionChanged: (s) => setState(() => _audience = s.first),
            ),
            const SizedBox(height: 16),
          ] else
            const Padding(padding: EdgeInsets.only(bottom: 16), child: Text('Will be sent to all your assigned members.')),
          TextFormField(controller: _title, decoration: const InputDecoration(labelText: 'Title'), validator: requiredValidator),
          const SizedBox(height: 12),
          TextFormField(controller: _msg, maxLines: 5, decoration: const InputDecoration(labelText: 'Message'), validator: requiredValidator),
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: _busy ? null : _send, icon: const Icon(Icons.send), label: const Text('Send')),
        ]),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../api.dart';
import '../utils.dart';

/// Create or edit a workout plan for a member (trainer/admin). Pops `true` when saved.
class WorkoutBuilderScreen extends StatefulWidget {
  final int memberId;
  final Map? plan;
  const WorkoutBuilderScreen({super.key, required this.memberId, this.plan});

  @override
  State<WorkoutBuilderScreen> createState() => _WorkoutBuilderScreenState();
}

class _Item {
  int? exerciseId;
  int day;
  final TextEditingController sets;
  final TextEditingController reps;
  final TextEditingController rest;
  final TextEditingController notes;
  _Item({this.exerciseId, this.day = 1, String sets = '3', String reps = '10', String rest = '60', String notes = ''})
      : sets = TextEditingController(text: sets),
        reps = TextEditingController(text: reps),
        rest = TextEditingController(text: rest),
        notes = TextEditingController(text: notes);
}

class _WorkoutBuilderScreenState extends State<WorkoutBuilderScreen> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.plan?['title'] ?? '');
  late final _goal = TextEditingController(text: widget.plan?['goal'] ?? '');
  late String? _start = widget.plan?['start_date'] == null ? todayStr() : fmtDate(widget.plan!['start_date']);
  late String? _end = widget.plan?['end_date'] == null ? null : fmtDate(widget.plan!['end_date']);
  List _exercises = [];
  final List<_Item> _items = [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final e in (widget.plan?['exercises'] as List? ?? [])) {
      _items.add(_Item(
        exerciseId: e['exercise_id'],
        day: e['day_of_week'],
        sets: '${e['sets']}',
        reps: '${e['reps']}',
        rest: '${e['rest_seconds']}',
        notes: '${e['notes'] ?? ''}',
      ));
    }
    if (_items.isEmpty) _items.add(_Item());
    _load();
  }

  Future<void> _load() async {
    try {
      _exercises = await Api.get('/exercises');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_items.any((i) => i.exerciseId == null)) {
      showSnack(context, 'Choose an exercise for every row', error: true);
      return;
    }
    setState(() => _busy = true);
    final body = {
      'member_id': widget.memberId,
      'title': _title.text.trim(),
      'goal': _goal.text.trim(),
      'start_date': _start,
      'end_date': _end,
      'exercises': [
        for (final i in _items)
          {
            'exercise_id': i.exerciseId,
            'day_of_week': i.day,
            'sets': int.tryParse(i.sets.text) ?? 3,
            'reps': i.reps.text.trim().isEmpty ? '10' : i.reps.text.trim(),
            'rest_seconds': int.tryParse(i.rest.text) ?? 60,
            'notes': i.notes.text.trim().isEmpty ? null : i.notes.text.trim(),
          }
      ],
    };
    final ok = await runAction(
      context,
      () => widget.plan == null ? Api.post('/workouts', body) : Api.put('/workouts/${widget.plan!['id']}', body),
      success: 'Workout plan saved',
    );
    if (mounted) setState(() => _busy = false);
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.plan == null ? 'New workout plan' : 'Edit workout plan')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                TextFormField(controller: _title, decoration: const InputDecoration(labelText: 'Plan title *'), validator: requiredValidator),
                const SizedBox(height: 12),
                TextFormField(controller: _goal, decoration: const InputDecoration(labelText: 'Goal (e.g. lose 5 kg)')),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pickDate(context, initial: _start);
                        if (d != null) setState(() => _start = d);
                      },
                      child: Text('Start: ${_start ?? '-'}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pickDate(context, initial: _end ?? _start);
                        if (d != null) setState(() => _end = d);
                      },
                      child: Text('End: ${_end ?? '-'}'),
                    ),
                  ),
                ]),
                SectionTitle('Exercises (${_items.length})'),
                if (_exercises.isEmpty) const Text('No exercises in the library yet. Add some from Exercises.'),
                for (var idx = 0; idx < _items.length; idx++) _itemCard(idx),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _items.add(_Item(day: _items.isEmpty ? 1 : _items.last.day))),
                  icon: const Icon(Icons.add),
                  label: const Text('Add exercise'),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: Text(_busy ? 'Saving...' : 'Save plan'),
                ),
              ]),
            ),
    );
  }

  Widget _itemCard(int idx) {
    final it = _items[idx];
    return Card(
      key: ObjectKey(it),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _exercises.any((e) => e['id'] == it.exerciseId) ? it.exerciseId : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Exercise'),
                items: [for (final e in _exercises) DropdownMenuItem(value: e['id'] as int, child: Text('${e['name']} (${e['muscle_group'] ?? ''})', overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => it.exerciseId = v),
              ),
            ),
            IconButton(
              onPressed: _items.length == 1 ? null : () => setState(() => _items.removeAt(idx)),
              icon: const Icon(Icons.delete_outline),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              flex: 3,
              child: DropdownButtonFormField<int>(
                initialValue: it.day,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Day'),
                items: [for (var d = 1; d <= 7; d++) DropdownMenuItem(value: d, child: Text(weekdays[d]))],
                onChanged: (v) => setState(() => it.day = v ?? 1),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(flex: 2, child: TextFormField(controller: it.sets, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Sets'))),
            const SizedBox(width: 6),
            Expanded(flex: 2, child: TextFormField(controller: it.reps, decoration: const InputDecoration(labelText: 'Reps'))),
            const SizedBox(width: 6),
            Expanded(flex: 2, child: TextFormField(controller: it.rest, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Rest s'))),
          ]),
          const SizedBox(height: 8),
          TextFormField(controller: it.notes, decoration: const InputDecoration(labelText: 'Notes (optional)')),
        ]),
      ),
    );
  }
}

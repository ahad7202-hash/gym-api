import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api.dart';
import '../auth.dart';
import '../utils.dart';

/// Exercise library used by workout plans (admin + trainer).
class ExercisesScreen extends StatefulWidget {
  final bool embedded;
  const ExercisesScreen({super.key, this.embedded = false});

  @override
  State<ExercisesScreen> createState() => _ExercisesScreenState();
}

class _ExercisesScreenState extends State<ExercisesScreen> {
  final _key = GlobalKey<AsyncViewState<List>>();

  Future<void> _add() async {
    final name = TextEditingController();
    final group = TextEditingController();
    final ins = TextEditingController();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('New exercise'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Name'), validator: requiredValidator),
            const SizedBox(height: 10),
            TextFormField(controller: group, decoration: const InputDecoration(labelText: 'Muscle group (e.g. Chest)')),
            const SizedBox(height: 10),
            TextFormField(controller: ins, maxLines: 3, decoration: const InputDecoration(labelText: 'How to do it')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(c, true) : null, child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (await runAction(context, () => Api.post('/exercises', {'name': name.text.trim(), 'muscle_group': group.text.trim(), 'instructions': ins.text.trim()}),
        success: 'Exercise added')) {
      _key.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.read<AuthProvider>().role == 'admin';
    final body = AsyncView<List>(
      key: _key,
      load: () async => List.from(await Api.get('/exercises')),
      builder: (context, list, reload) {
        final groups = <String, List>{};
        for (final e in list) {
          groups.putIfAbsent('${e['muscle_group'] ?? 'Other'}', () => []).add(e);
        }
        return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 88), children: [
          if (list.isEmpty) const EmptyView('No exercises yet', icon: Icons.list_alt),
          for (final g in groups.entries) ...[
            SectionTitle(g.key),
            for (final e in g.value)
              Card(
                child: ListTile(
                  title: Text('${e['name']}'),
                  subtitle: e['instructions'] == null ? null : Text('${e['instructions']}'),
                  trailing: isAdmin
                      ? IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (!await confirm(context, 'Delete exercise', 'Delete ${e['name']}?', ok: 'Delete') || !context.mounted) return;
                            if (await runAction(context, () => Api.delete('/exercises/${e['id']}'), success: 'Deleted')) reload();
                          },
                        )
                      : null,
                ),
              ),
          ],
        ]);
      },
    );
    final fab = FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add exercise'));
    if (widget.embedded) return Scaffold(floatingActionButton: fab, body: body);
    return Scaffold(appBar: AppBar(title: const Text('Exercise library')), floatingActionButton: fab, body: body);
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api.dart';
import '../auth.dart';
import '../utils.dart';

/// FR-10: notification center for every role.
class NotificationsScreen extends StatefulWidget {
  final bool embedded; // true when used as a tab (no own AppBar)
  const NotificationsScreen({super.key, this.embedded = false});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _key = GlobalKey<AsyncViewState<Map>>();

  IconData _icon(String type) => switch (type) {
        'payment' => Icons.payments,
        'membership' => Icons.card_membership,
        'reminder' => Icons.alarm,
        'workout' => Icons.fitness_center,
        'progress' => Icons.monitor_weight,
        'announcement' => Icons.campaign,
        _ => Icons.notifications,
      };

  @override
  Widget build(BuildContext context) {
    final body = AsyncView<Map>(
      key: _key,
      load: () async => Map.from(await Api.get('/notifications')),
      builder: (context, data, reload) {
        final items = data['items'] as List;
        return ListView(padding: const EdgeInsets.all(12), children: [
          if (items.isEmpty) const EmptyView('No notifications', icon: Icons.notifications_none),
          for (final n in items)
            Card(
              color: n['is_read'] == 0 ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4) : null,
              child: ListTile(
                leading: Icon(_icon('${n['type']}')),
                title: Text('${n['title']}', style: TextStyle(fontWeight: n['is_read'] == 0 ? FontWeight.bold : FontWeight.normal)),
                subtitle: Text('${n['message']}\n${fmtDateTime(n['created_at'])}'),
                isThreeLine: true,
                onTap: n['is_read'] == 0
                    ? () async {
                        await runAction(context, () => Api.put('/notifications/${n['id']}/read'));
                        reload();
                      }
                    : null,
              ),
            ),
        ]);
      },
    );
    final markAll = IconButton(
      tooltip: 'Mark all as read',
      icon: const Icon(Icons.done_all),
      onPressed: () async {
        await runAction(context, () => Api.put('/notifications/read-all'));
        _key.currentState?.reload();
      },
    );
    if (widget.embedded) {
      return Column(children: [
        Align(alignment: Alignment.centerRight, child: markAll),
        Expanded(child: body),
      ]);
    }
    return Scaffold(appBar: AppBar(title: const Text('Notifications'), actions: [markAll]), body: body);
  }
}

/// Profile: edit name/phone, change password, logout.
class ProfileScreen extends StatefulWidget {
  final bool embedded;
  const ProfileScreen({super.key, this.embedded = false});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _name;
  late final TextEditingController _phone;

  @override
  void initState() {
    super.initState();
    final u = context.read<AuthProvider>().user ?? {};
    _name = TextEditingController(text: '${u['name'] ?? ''}');
    _phone = TextEditingController(text: '${u['phone'] ?? ''}');
  }

  Future<void> _save() async {
    final auth = context.read<AuthProvider>();
    await runAction(context, () async {
      final u = await Api.put('/auth/profile', {'name': _name.text, 'phone': _phone.text});
      await auth.updateUser(Map<String, dynamic>.from(u));
    }, success: 'Profile saved');
  }

  Future<void> _changePassword() async {
    final cur = TextEditingController();
    final nw = TextEditingController();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Change password'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: cur, obscureText: true, decoration: const InputDecoration(labelText: 'Current password'), validator: requiredValidator),
            const SizedBox(height: 12),
            TextFormField(
              controller: nw,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password (min 6)'),
              validator: (v) => (v ?? '').length < 6 ? 'At least 6 characters' : null,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(c, true) : null, child: const Text('Change')),
        ],
      ),
    );
    if (ok == true && mounted) {
      await runAction(context, () => Api.put('/auth/password', {'current_password': cur.text, 'new_password': nw.text}), success: 'Password changed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final u = auth.user ?? {};
    final body = ListView(padding: const EdgeInsets.all(16), children: [
      Center(child: CircleAvatar(radius: 36, child: Text(auth.name.isNotEmpty ? auth.name[0].toUpperCase() : '?', style: const TextStyle(fontSize: 28)))),
      const SizedBox(height: 8),
      Center(child: Text('${u['email'] ?? ''}')),
      Center(child: Padding(padding: const EdgeInsets.only(top: 4), child: StatusChip('active', label: cap(auth.role)))),
      const SizedBox(height: 24),
      TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
      const SizedBox(height: 12),
      TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Phone'), keyboardType: TextInputType.phone),
      const SizedBox(height: 12),
      FilledButton(onPressed: _save, child: const Text('Save profile')),
      const SizedBox(height: 24),
      OutlinedButton.icon(onPressed: _changePassword, icon: const Icon(Icons.lock_reset), label: const Text('Change password')),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
        onPressed: () async {
          if (await confirm(context, 'Log out', 'Do you want to log out?', ok: 'Log out')) {
            if (context.mounted) await context.read<AuthProvider>().logout();
          }
        },
        icon: const Icon(Icons.logout),
        label: const Text('Log out'),
      ),
      const SizedBox(height: 16),
      Text('Server: ${Api.baseUrl}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Colors.grey)),
    ]);
    if (widget.embedded) return body;
    return Scaffold(appBar: AppBar(title: const Text('My profile')), body: body);
  }
}

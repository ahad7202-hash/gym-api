import 'package:flutter/material.dart';

import 'api.dart';

// ---------- Formatting ----------

num toNum(dynamic v) => v is num ? v : num.tryParse('${v ?? 0}') ?? 0;

String money(dynamic v) {
  final n = toNum(v);
  final neg = n < 0;
  final parts = n.abs().toStringAsFixed(n % 1 == 0 ? 0 : 2).split('.');
  final buf = StringBuffer();
  final s = parts[0];
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return '${neg ? '-' : ''}৳${buf.toString()}${parts.length > 1 ? '.${parts[1]}' : ''}';
}

String fmtDate(dynamic v) {
  final s = '${v ?? ''}';
  return s.length >= 10 ? s.substring(0, 10) : (s.isEmpty ? '-' : s);
}

String fmtDateTime(dynamic v) {
  final s = '${v ?? ''}';
  return s.length >= 16 ? s.substring(0, 16).replaceFirst('T', ' ') : (s.isEmpty ? '-' : s);
}

String fmtTime(dynamic v) {
  final s = '${v ?? ''}';
  return s.length >= 16 ? s.substring(11, 16) : '-';
}

String todayStr() => DateTime.now().toIso8601String().substring(0, 10);
String thisMonth() => DateTime.now().toIso8601String().substring(0, 7);

const weekdays = ['', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

Color statusColor(String? status) {
  switch (status) {
    case 'active':
      return Colors.green;
    case 'pending':
      return Colors.blue;
    case 'frozen':
      return Colors.indigo;
    case 'expired':
      return Colors.red;
    case 'cancelled':
      return Colors.grey;
    case 'due':
      return Colors.orange;
    default:
      return Colors.blueGrey;
  }
}

// ---------- Small widgets ----------

class StatusChip extends StatelessWidget {
  final String status;
  final String? label;
  const StatusChip(this.status, {super.key, this.label});

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(label ?? cap(status), style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

class StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const StatCard({super.key, required this.title, required this.value, required this.icon, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              CircleAvatar(radius: 16, backgroundColor: color.withValues(alpha: 0.15), child: Icon(icon, color: color, size: 18)),
              const SizedBox(height: 8),
              FittedBox(child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
              Text(title, style: TextStyle(color: Colors.grey.shade700, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  final String text;
  final IconData icon;
  const EmptyView(this.text, {super.key, this.icon = Icons.inbox_outlined});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: Colors.grey),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Loads data with [load] and shows a spinner, an error with Retry, or [builder].
/// The builder gets a `reload` callback; content supports pull-to-refresh.
class AsyncView<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  const AsyncView({super.key, required this.load, required this.builder});

  @override
  State<AsyncView<T>> createState() => AsyncViewState<T>();
}

class AsyncViewState<T> extends State<AsyncView<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    if (mounted) setState(() => _loading = _data == null);
    try {
      final d = await widget.load();
      if (mounted) setState(() {
        _data = d;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 40),
            const SizedBox(height: 8),
            Text('$_error', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Retry')),
          ]),
        ),
      );
    }
    return RefreshIndicator(onRefresh: reload, child: widget.builder(context, _data as T, reload));
  }
}

void showSnack(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), backgroundColor: error ? Colors.red.shade700 : null));
}

Future<bool> confirm(BuildContext context, String title, String message, {String ok = 'Yes'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

/// Runs an API action, shows a success or error snackbar, returns true on success.
Future<bool> runAction(BuildContext context, Future<dynamic> Function() action, {String? success}) async {
  try {
    await action();
    if (context.mounted && success != null) showSnack(context, success);
    return true;
  } on ApiException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
  } catch (e) {
    if (context.mounted) showSnack(context, '$e', error: true);
  }
  return false;
}

String? requiredValidator(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

String? numberValidator(String? v, {bool required = true}) {
  if (v == null || v.trim().isEmpty) return required ? 'Required' : null;
  return num.tryParse(v.trim()) == null ? 'Enter a number' : null;
}

Future<String?> pickDate(BuildContext context, {String? initial}) async {
  final init = DateTime.tryParse(initial ?? '') ?? DateTime.now();
  final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(1940), lastDate: DateTime(2100));
  return d?.toIso8601String().substring(0, 10);
}

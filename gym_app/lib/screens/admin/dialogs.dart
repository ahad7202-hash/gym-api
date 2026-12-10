import 'package:flutter/material.dart';

import '../../api.dart';
import '../../utils.dart';

const paymentMethods = ['cash', 'bkash', 'nagad', 'card', 'bank'];

/// Record a payment against a membership. Returns true if saved.
Future<bool> showPaymentDialog(BuildContext context, {required int membershipId, required num due, String? title}) async {
  final amount = TextEditingController(text: due > 0 ? due.toString() : '');
  final note = TextEditingController();
  var method = 'cash';
  final form = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: Text(title ?? 'Record payment'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Due: ${money(due)}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextFormField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (৳)'),
              validator: (v) {
                final n = num.tryParse((v ?? '').trim());
                if (n == null || n <= 0) return 'Enter an amount above 0';
                if (n > due) return 'More than the due amount';
                return null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: method,
              decoration: const InputDecoration(labelText: 'Method'),
              items: [for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(cap(m)))],
              onChanged: (v) => setS(() => method = v ?? 'cash'),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(c, true) : null, child: const Text('Save')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  return runAction(
    context,
    () => Api.post('/payments', {'membership_id': membershipId, 'amount': num.parse(amount.text.trim()), 'method': method, 'note': note.text}),
    success: 'Payment recorded',
  );
}

/// Assign a new membership, or renew (queue after the current one). Returns true if saved.
Future<bool> showAssignPlanDialog(BuildContext context, {required int memberId, bool renew = false}) async {
  List plans;
  try {
    plans = await Api.get('/plans');
  } on ApiException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
    return false;
  }
  if (!context.mounted) return false;
  if (plans.isEmpty) {
    showSnack(context, 'Create a membership plan first (More → Plans)', error: true);
    return false;
  }
  Map plan = plans.first;
  final discount = TextEditingController(text: '0');
  final paid = TextEditingController();
  var method = 'cash';
  String? startDate;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setS) {
      final total = toNum(plan['price']) - (num.tryParse(discount.text) ?? 0);
      return AlertDialog(
        title: Text(renew ? 'Renew membership' : 'Assign membership'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<int>(
              initialValue: plan['id'],
              decoration: const InputDecoration(labelText: 'Plan'),
              items: [
                for (final p in plans) DropdownMenuItem(value: p['id'] as int, child: Text('${p['name']} • ${p['duration_days']} days • ${money(p['price'])}')),
              ],
              onChanged: (v) => setS(() => plan = plans.firstWhere((p) => p['id'] == v)),
            ),
            const SizedBox(height: 12),
            if (!renew)
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await pickDate(c, initial: startDate);
                  if (d != null) setS(() => startDate = d);
                },
                icon: const Icon(Icons.event),
                label: Text('Start: ${startDate ?? 'Today'}'),
              )
            else
              const Text('Starts the day after the current membership ends.', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            TextField(
              controller: discount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Discount (৳)'),
              onChanged: (_) => setS(() {}),
            ),
            const SizedBox(height: 8),
            Text('Total: ${money(total < 0 ? 0 : total)}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const Divider(height: 24),
            TextField(
              controller: paid,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Paid now (৳) - leave empty if unpaid'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: method,
              decoration: const InputDecoration(labelText: 'Payment method'),
              items: [for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(cap(m)))],
              onChanged: (v) => setS(() => method = v ?? 'cash'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      );
    }),
  );
  if (ok != true || !context.mounted) return false;
  return runAction(
    context,
    () => Api.post('/memberships', {
      'member_id': memberId,
      'plan_id': plan['id'],
      'renew': renew,
      'start_date': startDate,
      'discount': num.tryParse(discount.text) ?? 0,
      'payment_amount': num.tryParse(paid.text),
      'payment_method': method,
    }),
    success: renew ? 'Membership renewed' : 'Membership assigned',
  );
}

/// Search and pick a member. Returns the member map or null.
Future<Map?> pickMember(BuildContext context, {String title = 'Select member'}) {
  return showDialog<Map>(
    context: context,
    builder: (c) {
      var query = '';
      return StatefulBuilder(builder: (c, setS) {
        return AlertDialog(
          title: Text(title),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: Column(children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Name, email or phone'),
                onChanged: (v) => setS(() => query = v),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: FutureBuilder(
                  key: ValueKey(query),
                  future: Api.get('/members', {'q': query}),
                  builder: (c, snap) {
                    if (snap.hasError) return Center(child: Text('${snap.error}'));
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                    final list = snap.data as List;
                    if (list.isEmpty) return const EmptyView('No members found');
                    return ListView(children: [
                      for (final m in list)
                        ListTile(
                          title: Text('${m['name']}'),
                          subtitle: Text('${m['phone'] ?? m['email']}'),
                          trailing: StatusChip('${m['membership_status']}'),
                          onTap: () => Navigator.pop(c, m),
                        ),
                    ]);
                  },
                ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))],
        );
      });
    },
  );
}

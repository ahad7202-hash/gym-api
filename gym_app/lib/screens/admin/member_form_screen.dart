import 'package:flutter/material.dart';

import '../../api.dart';
import '../../utils.dart';
import 'dialogs.dart';

/// Add or edit a member (admin). Returns the member id when saved.
class MemberFormScreen extends StatefulWidget {
  final Map? member; // null = new member
  const MemberFormScreen({super.key, this.member});

  @override
  State<MemberFormScreen> createState() => _MemberFormScreenState();
}

class _MemberFormScreenState extends State<MemberFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.member?['name'] ?? '');
  late final _email = TextEditingController(text: widget.member?['email'] ?? '');
  late final _phone = TextEditingController(text: widget.member?['phone'] ?? '');
  late final _address = TextEditingController(text: widget.member?['address'] ?? '');
  late final _emergency = TextEditingController(text: widget.member?['emergency_contact'] ?? '');
  final _password = TextEditingController();
  final _discount = TextEditingController(text: '0');
  final _paid = TextEditingController();
  late String? _gender = widget.member?['gender'];
  late String? _dob = widget.member?['dob'] == null ? null : fmtDate(widget.member?['dob']);
  int? _planId;
  int? _trainerId;
  String _method = 'cash';
  List _plans = [];
  List _trainers = [];
  bool _busy = false;

  bool get _isNew => widget.member == null;

  @override
  void initState() {
    super.initState();
    if (_isNew) _loadOptions();
  }

  Future<void> _loadOptions() async {
    try {
      final r = await Future.wait([Api.get('/plans'), Api.get('/trainers')]);
      setState(() {
        _plans = r[0];
        _trainers = r[1];
      });
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final body = {
      'name': _name.text.trim(),
      'email': _email.text.trim(),
      'phone': _phone.text.trim(),
      'gender': _gender,
      'dob': _dob,
      'address': _address.text.trim(),
      'emergency_contact': _emergency.text.trim(),
      if (_password.text.isNotEmpty) 'password': _password.text,
      if (_isNew) ...{
        'trainer_id': _trainerId,
        'plan_id': _planId,
        'discount': num.tryParse(_discount.text) ?? 0,
        'payment_amount': num.tryParse(_paid.text),
        'payment_method': _method,
      },
    };
    try {
      if (_isNew) {
        final r = await Api.post('/members', body);
        if (!mounted) return;
        if (r['default_password'] != null) {
          await showDialog(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Member created'),
              content: Text('Login: ${_email.text.trim()}\nPassword: ${r['default_password']}\n\nAsk the member to change it after first login.'),
              actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
            ),
          );
        } else {
          showSnack(context, 'Member created');
        }
        if (mounted) Navigator.pop(context, r['id']);
      } else {
        await Api.put('/members/${widget.member!['id']}', body);
        if (mounted) {
          showSnack(context, 'Member updated');
          Navigator.pop(context, widget.member!['id']);
        }
      }
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plans.cast<Map?>().firstWhere((p) => p?['id'] == _planId, orElse: () => null);
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Add member' : 'Edit member')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Full name *'), validator: requiredValidator),
          gap,
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email (used to log in) *'),
            validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email',
          ),
          gap,
          TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
          gap,
          TextFormField(
            controller: _password,
            obscureText: true,
            decoration: InputDecoration(labelText: _isNew ? 'Password (empty = member123)' : 'New password (leave empty to keep)'),
            validator: (v) => (v ?? '').isNotEmpty && v!.length < 6 ? 'At least 6 characters' : null,
          ),
          gap,
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _gender,
                decoration: const InputDecoration(labelText: 'Gender'),
                items: const [
                  DropdownMenuItem(value: 'male', child: Text('Male')),
                  DropdownMenuItem(value: 'female', child: Text('Female')),
                  DropdownMenuItem(value: 'other', child: Text('Other')),
                ],
                onChanged: (v) => setState(() => _gender = v),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () async {
                  final d = await pickDate(context, initial: _dob ?? '2000-01-01');
                  if (d != null) setState(() => _dob = d);
                },
                icon: const Icon(Icons.cake_outlined),
                label: Text(_dob ?? 'Date of birth'),
              ),
            ),
          ]),
          gap,
          TextFormField(controller: _address, decoration: const InputDecoration(labelText: 'Address')),
          gap,
          TextFormField(controller: _emergency, decoration: const InputDecoration(labelText: 'Emergency contact')),
          if (_isNew) ...[
            const SectionTitle('Trainer & membership (optional)'),
            DropdownButtonFormField<int?>(
              initialValue: _trainerId,
              decoration: const InputDecoration(labelText: 'Trainer'),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('No trainer')),
                for (final t in _trainers) DropdownMenuItem<int?>(value: t['id'] as int, child: Text('${t['name']} (${t['specialization'] ?? ''})')),
              ],
              onChanged: (v) => setState(() => _trainerId = v),
            ),
            gap,
            DropdownButtonFormField<int?>(
              initialValue: _planId,
              decoration: const InputDecoration(labelText: 'Membership plan'),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('No plan now')),
                for (final p in _plans) DropdownMenuItem<int?>(value: p['id'] as int, child: Text('${p['name']} • ${money(p['price'])}')),
              ],
              onChanged: (v) => setState(() => _planId = v),
            ),
            if (plan != null) ...[
              gap,
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: _discount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Discount (৳)'),
                    validator: (v) => numberValidator(v, required: false),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _paid,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: 'Paid now (of ${money(toNum(plan['price']) - (num.tryParse(_discount.text) ?? 0))})'),
                    validator: (v) => numberValidator(v, required: false),
                  ),
                ),
              ]),
              gap,
              DropdownButtonFormField<String>(
                initialValue: _method,
                decoration: const InputDecoration(labelText: 'Payment method'),
                items: [for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(cap(m)))],
                onChanged: (v) => setState(() => _method = v ?? 'cash'),
              ),
            ],
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(_busy ? 'Saving...' : 'Save'),
          ),
        ]),
      ),
    );
  }
}

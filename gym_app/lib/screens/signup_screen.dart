import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api.dart';
import '../auth.dart';
import '../utils.dart';
import '../widgets/fancy.dart';

/// Public sign-up for new gym members. Staff accounts (trainers) are created by the admin.
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AuthProvider>().register(
            name: _name.text,
            email: _email.text,
            phone: _phone.text,
            password: _password.text,
          );
      // Logged in: close this screen; the app shows the member home.
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, foregroundColor: Colors.white),
      body: Stack(children: [
        const Positioned.fill(child: GradientBackground()),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: Fancy.hotGradient,
                      boxShadow: [BoxShadow(color: Fancy.pink.withValues(alpha: 0.5), blurRadius: 24)],
                    ),
                    child: const Icon(Icons.person_add_alt_1, color: Colors.white, size: 32),
                  ),
                  const SizedBox(height: 12),
                  const Text('JOIN THE GYM',
                      style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 2)),
                  const SizedBox(height: 4),
                  Text('Create your member account in a minute',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8))),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.30), blurRadius: 40, offset: const Offset(0, 18)),
                      ],
                    ),
                    child: Form(
                      key: _form,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        TextFormField(
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration: Fancy.input('Full name', Icons.person_outline),
                          validator: requiredValidator,
                        ),
                        gap,
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          decoration: Fancy.input('Email', Icons.alternate_email),
                          validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim())
                              ? null
                              : 'Enter a valid email',
                        ),
                        gap,
                        TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.next,
                          decoration: Fancy.input('Phone (optional)', Icons.phone_outlined),
                        ),
                        gap,
                        TextFormField(
                          controller: _password,
                          obscureText: _hide,
                          decoration: Fancy.input(
                            'Password (min 6 characters)',
                            Icons.lock_outline,
                            suffix: IconButton(
                              icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                  color: Colors.grey.shade600),
                              onPressed: () => setState(() => _hide = !_hide),
                            ),
                          ),
                          validator: (v) => (v ?? '').length < 6 ? 'At least 6 characters' : null,
                        ),
                        gap,
                        TextFormField(
                          controller: _confirm,
                          obscureText: _hide,
                          decoration: Fancy.input('Confirm password', Icons.lock_outline),
                          validator: (v) => v != _password.text ? 'Passwords do not match' : null,
                          onFieldSubmitted: (_) => _submit(),
                        ),
                        if (_error != null) ...[
                          gap,
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration:
                                BoxDecoration(color: const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(12)),
                            child: Row(children: [
                              const Icon(Icons.error_outline, color: Color(0xFFC62828), size: 20),
                              const SizedBox(width: 8),
                              Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFFC62828)))),
                            ]),
                          ),
                        ],
                        const SizedBox(height: 20),
                        GradientButton(
                          onPressed: _busy ? null : _submit,
                          child: _busy
                              ? const SizedBox(
                                  height: 22,
                                  width: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                              : const Text('SIGN UP'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          style: TextButton.styleFrom(foregroundColor: Fancy.violet),
                          child: const Text('Already have an account? Log in',
                              style: TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'After signing up, visit the front desk to choose a membership plan.\n'
                    'Trainers and staff: ask the gym admin to create your account.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.7)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

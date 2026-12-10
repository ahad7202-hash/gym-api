import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets/fancy.dart';

/// "Forgot password?" in two steps:
///   1. Enter your email -> the server sends a 6-digit code (valid 10 minutes).
///   2. Enter the code and a new password -> password is changed.
/// Pops with the email when done, so the login screen can fill it in.
class ForgotPasswordScreen extends StatefulWidget {
  final String initialEmail;
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailForm = GlobalKey<FormState>();
  final _resetForm = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  int _step = 1; // 1 = enter email, 2 = enter code + new password
  bool _busy = false;
  bool _hide = true;
  String? _error;
  String? _info;
  int _resendIn = 0; // seconds until "Resend code" is allowed
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_email, _code, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  void _startResendTimer() {
    _timer?.cancel();
    setState(() => _resendIn = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  Future<void> _sendCode() async {
    if (_step == 1 && !_emailForm.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await Api.post('/auth/forgot-password', {'email': _email.text.trim()});
      setState(() {
        _info = res['message'] ?? 'Code sent. Check your email.';
        _step = 2;
      });
      _startResendTimer();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    if (!_resetForm.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.post('/auth/reset-password', {
        'email': _email.text.trim(),
        'code': _code.text.trim(),
        'new_password': _password.text,
      });
      if (mounted) Navigator.pop(context, _email.text.trim());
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
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: Fancy.hotGradient,
                      boxShadow: [BoxShadow(color: Fancy.pink.withValues(alpha: 0.5), blurRadius: 24)],
                    ),
                    child: Icon(_step == 1 ? Icons.lock_reset : Icons.mark_email_read_outlined, color: Colors.white, size: 36),
                  ),
                  const SizedBox(height: 12),
                  Text(_step == 1 ? 'FORGOT PASSWORD?' : 'ENTER YOUR CODE',
                      style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 2)),
                  const SizedBox(height: 4),
                  Text(_step == 1 ? 'No worries, it happens to everyone 💪' : 'Almost there!',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8))),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.30), blurRadius: 40, offset: const Offset(0, 18)),
                      ],
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(
                        _step == 1
                            ? 'Enter the email you use to log in. We will send you a 6-digit code.'
                            : (_info ?? 'Enter the 6-digit code we sent to ${_email.text.trim()}.'),
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                      const SizedBox(height: 18),

                      // ---------- Step 1: email ----------
                      if (_step == 1)
                        Form(
                          key: _emailForm,
                          child: TextFormField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            decoration: Fancy.input('Email', Icons.alternate_email),
                            validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim())
                                ? null
                                : 'Enter a valid email',
                            onFieldSubmitted: (_) => _sendCode(),
                          ),
                        ),

                      // ---------- Step 2: code + new password ----------
                      if (_step == 2)
                        Form(
                          key: _resetForm,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            TextFormField(
                              controller: _code,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 24, letterSpacing: 10, fontWeight: FontWeight.w900, color: Fancy.navy),
                              decoration: Fancy.input('6-digit code', Icons.pin_outlined).copyWith(counterText: ''),
                              validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : 'Enter the 6-digit code',
                            ),
                            gap,
                            TextFormField(
                              controller: _password,
                              obscureText: _hide,
                              decoration: Fancy.input(
                                'New password (min 6 characters)',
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
                              decoration: Fancy.input('Confirm new password', Icons.lock_outline),
                              validator: (v) => v != _password.text ? 'Passwords do not match' : null,
                              onFieldSubmitted: (_) => _resetPassword(),
                            ),
                          ]),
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
                        onPressed: _busy ? null : (_step == 1 ? _sendCode : _resetPassword),
                        child: _busy
                            ? const SizedBox(
                                height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                            : Text(_step == 1 ? 'SEND CODE' : 'CHANGE PASSWORD'),
                      ),
                      if (_step == 2) ...[
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: (_busy || _resendIn > 0) ? null : _sendCode,
                          style: TextButton.styleFrom(foregroundColor: Fancy.violet),
                          child: Text(_resendIn > 0 ? 'Resend code in $_resendIn s' : 'Resend code'),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                    _step = 1;
                                    _error = null;
                                    _code.clear();
                                  }),
                          style: TextButton.styleFrom(foregroundColor: Colors.grey.shade700),
                          child: const Text('Use a different email'),
                        ),
                      ] else
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          style: TextButton.styleFrom(foregroundColor: Fancy.violet),
                          child: const Text('Back to log in', style: TextStyle(fontWeight: FontWeight.w600)),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'No access to your email? Ask the gym front desk - the admin can reset your password.',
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

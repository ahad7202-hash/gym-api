import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api.dart';
import '../auth.dart';
import '../utils.dart';
import '../widgets/fancy.dart';
import 'forgot_password_screen.dart';
import 'signup_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _slow = false; // login is taking long: the online server is waking up
  Timer? _slowTimer;
  bool _hide = true;
  String? _error;

  // Entrance animation: fade in and slide up slightly.
  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();
  late final Animation<double> _fade = CurvedAnimation(parent: _anim, curve: Curves.easeOut);
  late final Animation<Offset> _slide = Tween(begin: const Offset(0, 0.06), end: Offset.zero)
      .animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));

  @override
  void dispose() {
    _anim.dispose();
    _slowTimer?.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _slow = false;
      _error = null;
    });
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _busy) setState(() => _slow = true);
    });
    try {
      await context.read<AuthProvider>().login(_email.text, _password.text);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      _slowTimer?.cancel();
      if (mounted) setState(() {
        _busy = false;
        _slow = false;
      });
    }
  }

  Future<void> _serverSettings() async {
    final ctrl = TextEditingController(text: Api.baseUrl);
    final url = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Server address'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'API URL')),
          const SizedBox(height: 8),
          const Text('Emulator: http://10.0.2.2:3000/api\nPhone: http://<your PC IP>:3000/api',
              style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, Api.defaultBaseUrl), child: const Text('Reset')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    if (url != null && url.trim().isNotEmpty && mounted) {
      await context.read<AuthProvider>().setServer(url);
      if (mounted) showSnack(context, 'Server set to ${Api.baseUrl}');
    }
  }

  /// Opens the Forgot password screen. When the password was reset there, it
  /// returns the email, which we fill in so the user only types the new password.
  Future<void> _forgotPassword() async {
    final email = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => ForgotPasswordScreen(initialEmail: _email.text.trim())),
    );
    if (email != null && mounted) {
      setState(() {
        _email.text = email;
        _password.clear();
        _error = null;
      });
      showSnack(context, 'Password changed. Log in with your new password.');
    }
  }

  void _fill(String email, String pw) {
    setState(() {
      _email.text = email;
      _password.text = pw;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: Colors.white,
        actions: [
          IconButton(tooltip: 'Server address', onPressed: _serverSettings, icon: const Icon(Icons.settings_outlined)),
        ],
      ),
      body: Stack(children: [
        const Positioned.fill(child: GradientBackground()),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: FadeTransition(
                  opacity: _fade,
                  child: SlideTransition(
                    position: _slide,
                    child: Column(children: [
                      _header(),
                      const SizedBox(height: 26),
                      _card(),
                      const SizedBox(height: 22),
                      _demoAccounts(),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _header() {
    return Column(children: [
      Container(
        width: 88,
        height: 88,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
              colors: [Fancy.orange, Fancy.pink], begin: Alignment.topLeft, end: Alignment.bottomRight),
          boxShadow: [BoxShadow(color: Fancy.pink.withValues(alpha: 0.55), blurRadius: 30, spreadRadius: 2)],
          border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 3),
        ),
        child: const Icon(Icons.fitness_center, size: 44, color: Colors.white),
      ),
      const SizedBox(height: 16),
      const Text('GYM MANAGER',
          style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 3)),
      const SizedBox(height: 6),
      Text('Train hard. Track smarter.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 15, letterSpacing: 0.5)),
    ]);
  }

  Widget _card() {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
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
          const Text('Welcome back 👋', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Fancy.navy)),
          const SizedBox(height: 4),
          Text('Log in to continue your fitness journey', style: TextStyle(color: Colors.grey.shade600)),
          const SizedBox(height: 22),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: Fancy.input('Email', Icons.alternate_email),
            validator: requiredValidator,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _password,
            obscureText: _hide,
            decoration: Fancy.input(
              'Password',
              Icons.lock_outline,
              suffix: IconButton(
                icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    color: Colors.grey.shade600),
                onPressed: () => setState(() => _hide = !_hide),
              ),
            ),
            validator: requiredValidator,
            onFieldSubmitted: (_) => _login(),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _forgotPassword,
              style: TextButton.styleFrom(foregroundColor: Fancy.violet),
              child: const Text('Forgot password?', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 4),
          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const Icon(Icons.error_outline, color: Color(0xFFC62828), size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFFC62828)))),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          GradientButton(
            onPressed: _busy ? null : _login,
            child: _busy
                ? const SizedBox(
                    height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('LOG IN'),
                    SizedBox(width: 8),
                    Icon(Icons.arrow_forward_rounded, size: 20),
                  ]),
          ),
          if (_slow)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Waking up the gym server... the first login after a break can take up to a minute.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
            ),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: Divider(color: Colors.grey.shade300)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('New here?', style: TextStyle(color: Colors.grey.shade500, fontSize: 13)),
            ),
            Expanded(child: Divider(color: Colors.grey.shade300)),
          ]),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupScreen())),
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: const Text('Create a member account', style: TextStyle(fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              foregroundColor: Fancy.blue,
              minimumSize: const Size.fromHeight(50),
              side: const BorderSide(color: Fancy.blue, width: 1.4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _demoAccounts() {
    Widget pill(String label, IconData icon, String email, String pw) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Material(
            color: Colors.white.withValues(alpha: 0.14),
            shape: StadiumBorder(side: BorderSide(color: Colors.white.withValues(alpha: 0.35))),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => _fill(email, pw),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 16, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        );
    return Column(children: [
      Text('Try a demo account', style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 13)),
      const SizedBox(height: 10),
      Wrap(alignment: WrapAlignment.center, runSpacing: 8, children: [
        pill('Admin', Icons.admin_panel_settings_outlined, 'admin@gym.com', 'admin123'),
        pill('Trainer', Icons.sports_outlined, 'trainer1@gym.com', 'trainer123'),
        pill('Member', Icons.person_outline, 'member1@gym.com', 'member123'),
      ]),
      const SizedBox(height: 14),
      Text('Server: ${Api.baseUrl}', style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.5))),
    ]);
  }
}

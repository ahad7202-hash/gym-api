import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Lets us close pushed screens when the user logs out (or the session expires).
final navigatorKey = GlobalKey<NavigatorState>();

/// Holds the logged-in user and token; persists them between app launches.
class AuthProvider extends ChangeNotifier {
  Map<String, dynamic>? user;
  bool ready = false;

  String get role => user?['role'] ?? '';
  String get name => user?['name'] ?? '';
  int? get memberId => user?['member_id'];
  int? get trainerId => user?['trainer_id'];
  bool get isLoggedIn => user != null;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('baseUrl');
    // An app built for the online server always starts with it, even if an older
    // version saved the PC's Wi-Fi address.
    final builtInOnline = Api.defaultBaseUrl.startsWith('https://');
    Api.baseUrl = (savedUrl == null || (builtInOnline && !savedUrl.startsWith('https://')))
        ? Api.defaultBaseUrl
        : savedUrl;
    if (savedUrl != Api.baseUrl) await prefs.setString('baseUrl', Api.baseUrl);
    Api.token = prefs.getString('token');
    Api.onUnauthorized = () => logout();
    Api.onServerChanged = (url) async {
      await prefs.setString('baseUrl', url);
      notifyListeners();
    };
    // Find the server now (in the background) so the first login is quick.
    Api.ensureServer();
    final saved = prefs.getString('user');
    if (Api.token != null && saved != null) {
      user = jsonDecode(saved);
      try {
        // Refresh profile; a 401 here logs out via onUnauthorized.
        final me = await Api.get('/auth/me');
        user = Map<String, dynamic>.from(me);
        await prefs.setString('user', jsonEncode(user));
      } on ApiException catch (e) {
        if (e.status == 401) user = null;
        // Network errors: keep the saved session so the app still opens.
      }
    }
    ready = true;
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    await Api.ensureServer();
    final res = await Api.post('/auth/login', {'email': email.trim(), 'password': password});
    Api.token = res['token'];
    user = Map<String, dynamic>.from(res['user']);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', Api.token!);
    await prefs.setString('user', jsonEncode(user));
    notifyListeners();
  }

  /// Public sign-up: creates a Member account and logs in.
  Future<void> register({required String name, required String email, String? phone, required String password}) async {
    await Api.ensureServer();
    final res = await Api.post('/auth/register', {'name': name.trim(), 'email': email.trim(), 'phone': phone?.trim(), 'password': password});
    Api.token = res['token'];
    user = Map<String, dynamic>.from(res['user']);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', Api.token!);
    await prefs.setString('user', jsonEncode(user));
    notifyListeners();
  }

  Future<void> updateUser(Map<String, dynamic> u) async {
    user = {...?user, ...u};
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user', jsonEncode(user));
    notifyListeners();
  }

  Future<void> logout() async {
    navigatorKey.currentState?.popUntil((r) => r.isFirst);
    Api.token = null;
    user = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('user');
    notifyListeners();
  }

  Future<void> setServer(String url) async {
    var u = url.trim();
    if (u.endsWith('/')) u = u.substring(0, u.length - 1);
    Api.baseUrl = u;
    await Api.ensureServer(force: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('baseUrl', Api.baseUrl);
    notifyListeners();
  }
}

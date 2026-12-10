import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'discovery_stub.dart' if (dart.library.io) 'discovery_io.dart';

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);
  @override
  String toString() => message;
}

/// Small HTTP client for the Gym API. Adds the login token and turns
/// error responses into [ApiException] with a readable message.
class Api {
  /// Android emulator reaches the PC's localhost at 10.0.2.2; Chrome/Windows use localhost.
  /// For a real phone, change it on the login screen to `http://PC-IP:3000/api`.
  /// A phone build can bake in the PC's address: --dart-define=API_URL=http://192.168.x.x:3000/api
  static const _builtInUrl = String.fromEnvironment('API_URL');
  static String get defaultBaseUrl => _builtInUrl.isNotEmpty
      ? _builtInUrl
      : (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          ? 'http://10.0.2.2:3000/api'
          : 'http://localhost:3000/api';
  static String baseUrl = defaultBaseUrl;

  /// Online server (Render, https). It may be asleep and need up to a minute to wake up,
  /// so we wait longer and never search the Wi-Fi for it.
  static bool get isOnline => baseUrl.startsWith('https://');
  static Duration get _requestTimeout => isOnline ? const Duration(seconds: 75) : const Duration(seconds: 15);
  static String? token;
  static void Function()? onUnauthorized;

  /// Called when the app found the server at a new address (the PC's IP changed).
  static Future<void> Function(String url)? onServerChanged;

  static DateTime? _lastOk;
  static Future<bool>? _checking;

  /// Makes sure the server answers. If it doesn't, searches the Wi-Fi for it and
  /// switches to the new address. Returns true when a server is reachable.
  static Future<bool> ensureServer({bool force = false}) {
    if (!force && _lastOk != null && DateTime.now().difference(_lastOk!) < const Duration(minutes: 2)) {
      return Future.value(true);
    }
    return _checking ??= _ensure().whenComplete(() => _checking = null);
  }

  static Future<bool> _ensure() async {
    if (await _answers(baseUrl)) return _ok();
    if (kIsWeb || isOnline) return false;
    final found = await findGymServer();
    if (found == null) return false;
    baseUrl = found;
    await onServerChanged?.call(found);
    return _ok();
  }

  static bool _ok() {
    _lastOk = DateTime.now();
    return true;
  }

  static Future<bool> _answers(String url) async {
    try {
      final res = await http
          .get(Uri.parse('$url/health'))
          .timeout(url.startsWith('https://') ? const Duration(seconds: 75) : const Duration(seconds: 3));
      return res.statusCode == 200 || res.statusCode == 500; // 500 = server up, database starting
    } catch (_) {
      return false;
    }
  }

  static Future<dynamic> get(String path, [Map<String, dynamic>? query]) => _send('GET', path, query: query);
  static Future<dynamic> post(String path, [Object? body]) => _send('POST', path, body: body ?? {});
  static Future<dynamic> put(String path, [Object? body]) => _send('PUT', path, body: body ?? {});
  static Future<dynamic> delete(String path) => _send('DELETE', path);

  static Future<dynamic> _send(String method, String path,
      {Map<String, dynamic>? query, Object? body, bool retried = false}) async {
    var uri = Uri.parse('$baseUrl$path');
    if (query != null) {
      final q = <String, String>{};
      query.forEach((k, v) {
        if (v != null && '$v'.isNotEmpty) q[k] = '$v';
      });
      uri = uri.replace(queryParameters: q);
    }
    final req = http.Request(method, uri);
    req.headers['Content-Type'] = 'application/json';
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    if (body != null) req.body = jsonEncode(body);

    http.Response res;
    try {
      res = await http.Response.fromStream(await req.send().timeout(_requestTimeout));
    } catch (e) {
      // No answer: the PC's address may have changed. Search the Wi-Fi once and retry.
      _lastOk = null;
      final before = baseUrl;
      if (!retried && !isOnline && await ensureServer(force: true) && baseUrl != before) {
        return _send(method, path, query: query, body: body, retried: true);
      }
      if (isOnline) {
        throw ApiException(0, 'Cannot reach the gym server.\nCheck your internet connection and try again.');
      }
      throw ApiException(
          0,
          e is TimeoutException
              ? 'The server took too long to respond.'
              : 'Cannot find the gym server.\nMake sure the PC is on and connected to the same Wi-Fi as this phone.');
    }
    _lastOk = DateTime.now();

    dynamic data;
    try {
      data = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      data = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;

    final msg = (data is Map && data['message'] != null) ? data['message'].toString() : 'Error ${res.statusCode}';
    if (res.statusCode == 401 && token != null && !path.startsWith('/auth/login')) {
      onUnauthorized?.call();
    }
    throw ApiException(res.statusCode, msg);
  }
}

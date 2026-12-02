// The todone server. Since 24 Nov it lives with the web app at app.todone.today/api; the app calls it there, carrying
// the session cookie itself. The website (policies, pricing) stays at todone.today.
// Run against a local server with --dart-define=API=http://10.0.2.2:4000 (the emulator's name for this Mac).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const apiBase = String.fromEnvironment(
  'API',
  defaultValue: 'https://app.todone.today',
);
const site = 'https://todone.today';

class ApiError implements Exception {
  ApiError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

class Api {
  Api(this.cookies, {http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;
  // Session cookies by name, from Set-Cookie. Kept in secure storage by Session.
  Map<String, String> cookies;
  void Function()? onCookies;

  Future<dynamic> call(String method, String path, [Object? body]) async {
    final req = http.Request(method, Uri.parse('$apiBase/api$path'));
    if (cookies.isNotEmpty) {
      req.headers['cookie'] = cookies.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; ');
    }
    if (body != null) {
      req.headers['content-type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.Response r;
    try {
      r = await http.Response.fromStream(
        await _http.send(req).timeout(const Duration(seconds: 30)),
      );
    } catch (e) {
      debugPrint('todone api $method $path failed: $e');
      throw ApiError("Can't reach todone. Check your connection.");
    }
    _keep(r.headers['set-cookie']);
    final data = r.body.isEmpty
        ? null
        : (() {
            try {
              return jsonDecode(r.body);
            } catch (_) {
              return null;
            }
          })();
    if (r.statusCode >= 400) {
      final msg = data is Map ? (data['error'] ?? data['message']) : null;
      throw ApiError(
        msg is String ? msg : 'The server said ${r.statusCode}.',
        r.statusCode,
      );
    }
    return data;
  }

  // Raw bytes (a voice recording), with extra headers.
  Future<dynamic> upload(
    String path,
    List<int> bytes,
    String type,
    Map<String, String> headers,
  ) async {
    final req = http.Request('POST', Uri.parse('$apiBase/api$path'))
      ..bodyBytes = bytes
      ..headers.addAll({'content-type': type, ...headers});
    if (cookies.isNotEmpty) {
      req.headers['cookie'] = cookies.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; ');
    }
    final http.Response r;
    try {
      r = await http.Response.fromStream(
        await _http.send(req).timeout(const Duration(seconds: 120)),
      );
    } catch (_) {
      throw ApiError("Can't reach todone. Check your connection.");
    }
    final data = r.body.isEmpty ? null : jsonDecode(r.body);
    if (r.statusCode >= 400) {
      throw ApiError(
        (data is Map ? data['error'] as String? : null) ??
            'The server said ${r.statusCode}.',
        r.statusCode,
      );
    }
    return data;
  }

  // http joins several Set-Cookie headers with commas; split only where a new "name=" starts (dates have commas).
  void _keep(String? header) {
    if (header == null) return;
    var changed = false;
    for (final c in header.split(RegExp(r',(?=\s*[^;,=\s]+=)'))) {
      final pair = c.split(';').first.trim();
      final i = pair.indexOf('=');
      if (i <= 0) continue;
      final name = pair.substring(0, i);
      final value = pair.substring(i + 1);
      final gone =
          RegExp(
            r'max-age=0|expires=thu, 01 jan 1970',
            caseSensitive: false,
          ).hasMatch(c) ||
          value.isEmpty;
      if (gone) {
        changed |= cookies.remove(name) != null;
      } else if (cookies[name] != value) {
        cookies[name] = value;
        changed = true;
      }
    }
    if (changed) onCookies?.call();
  }
}

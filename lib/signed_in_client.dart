import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _secure = FlutterSecureStorage();

/// Keeps the phone signed in. A call that carries a sign-in gets the newest token, which is
/// renewed with the refresh token shortly before it runs out (or when the server says it
/// has). With no refresh token (an older server) calls pass through untouched, and a 401
/// signs the person out as before.
class SignedInClient extends http.BaseClient {
  SignedInClient(this.baseUrl, this._inner);
  final String baseUrl;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Only a real sign-in (a token that says when it runs out) can be renewed.
    final sent = request.headers['Authorization'];
    if (sent == null || _expiry(sent) == null || await _read('refresh') == null) {
      return _inner.send(request);
    }
    var token = await _read('token');
    if (token != null && _runsOutSoon(token) && await _renew(token)) token = await _read('token');
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    // A refused call did nothing, so it can be sent again. Only a plain request can be copied.
    final again = request is http.Request
        ? (http.Request(request.method, request.url)
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes)
        : null;
    final answer = await _inner.send(request);
    if (answer.statusCode != 401 || again == null || token == null || !await _renew(token)) return answer;
    await answer.stream.drain<void>();
    again.headers['Authorization'] = 'Bearer ${await _read('token')}';
    return _inner.send(again);
  }

  static Future<bool>? _busy; // one renewal at a time

  Future<bool> _renew(String used) => _busy ??= _doRenew(used).whenComplete(() => _busy = null);

  Future<bool> _doRenew(String used) async {
    if (await _read('token') != used) return true; // already renewed
    final refresh = await _read('refresh');
    if (refresh == null) return false;
    final r = await _inner.post(Uri.parse('$baseUrl/auth/refresh'),
        headers: {'Content-Type': 'application/json'}, body: jsonEncode({'refresh_token': refresh}));
    // Another part of the app (the background round) may have renewed it first: then it is fine.
    if (r.statusCode == 401) return await _read('token') != used;
    // busy or starting up: this is "no connection", not "signed out"
    if (r.statusCode != 200) throw http.ClientException('Could not renew the sign-in (${r.statusCode})');
    final j = jsonDecode(r.body) as Map;
    await _secure.write(key: 'refresh', value: j['refresh_token'] as String);
    await _secure.write(key: 'token', value: j['access_token'] as String);
    return true;
  }

  static Future<String?> _read(String key) async {
    try {
      return await _secure.read(key: key);
    } catch (_) {
      return null; // no secure storage (a test)
    }
  }

  static num? _expiry(String token) {
    try {
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1])));
      return (jsonDecode(payload) as Map)['exp'] as num;
    } catch (_) {
      return null;
    }
  }

  static bool _runsOutSoon(String token) {
    final exp = _expiry(token);
    return exp != null && exp - DateTime.now().millisecondsSinceEpoch / 1000 < 120;
  }
}

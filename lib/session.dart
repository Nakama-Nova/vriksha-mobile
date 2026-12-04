import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'config.dart';
import 'permissions.dart';

/// Who is signed in, and to which server.
class Session {
  Session(this.baseUrl, this.token, this.username, this.role, {this.allowed});
  final String baseUrl;
  final String token;
  final String username;
  String role; // the key of a built-in or custom role

  /// Set by whoever owns the sign-in state; runs once when the server refuses the token.
  void Function()? onExpired;
  bool _expired = false;

  void expire() {
    if (_expired) return; // a poll, a list and an upload can all fail together
    _expired = true;
    onExpired?.call();
  }

  ApiClient get api => ApiClient(baseUrl, token: token, onUnauthorized: expire);

  /// What the server says this person may do (GET /iam/me, wildcards kept). Null = not known
  /// (an old server, or nothing answered yet): the built-in role table decides.
  List<String>? allowed;

  /// May this person do [action], e.g. `payroll:payment:create`? Screens ask this, not the
  /// role name, because a role can be custom and its rights can be edited.
  bool can(String action) => permits(allowed ?? builtinActions[role] ?? const [], action);

  bool canAny(Iterable<String> actions) => actions.any(can);

  /// Which sidebar screens this person is shown (the desktop's NAV_ACTIONS).
  bool allows(String module) {
    if (module == 'home') return true;
    // People who are not on the attendance desk see their own pay.
    if (module == 'wages' && can('attendance:record:read_own') && !can('attendance:record:read_all')) return true;
    return canAny(_navActions[module] ?? const []);
  }

  /// Ask the server what this person may do. An old server (404) means "not known"; no
  /// answer keeps what was known, so the phone still opens offline.
  Future<void> refreshPermissions({SharedPreferences? prefs, ApiClient? client}) async {
    prefs ??= await SharedPreferences.getInstance();
    try {
      // Not [api]: a stale token must not use up the one sign-out before the app listens.
      final me = await (client ?? ApiClient(baseUrl, token: token)).getJson('/iam/me').timeout(const Duration(seconds: 5)) as Map;
      allowed = [for (final a in (me['allowed'] as List? ?? const [])) '$a'];
      if (me['role'] is String && (me['role'] as String).isNotEmpty) role = me['role'] as String;
      await prefs.setStringList('allowed', allowed!);
      await prefs.setString('role', role);
    } on ApiException catch (e) {
      if (e.status == 404) {
        allowed = null;
        await prefs.remove('allowed');
      }
    } on TimeoutException {
      // keep what was known
    }
  }
}

const _navActions = <String, List<String>>{
  'bill': ['sales:sale:create'],
  'history': ['sales:sale:read'],
  'orders': ['sales:order:read'],
  'buyers': ['sales:customer:read'],
  'letters': [
    'letters:quotation:issue', 'letters:order_confirmation:issue',
    'letters:purchase_receipt:issue', 'letters:completion_certificate:issue',
  ],
  'stock': ['items:item:read'],
  'materials': ['inventory:raw_material:read'],
  'purchases': ['purchases:purchase:create'],
  'places': ['inventory:stock_location:view'],
  'lab': ['lab:part:read'],
  'restoration': ['restoration:project:access'],
  'designs': ['restoration:project:access'],
  'machines': ['machines:tool:view'],
  'workforce': ['attendance:record:read_own', 'attendance:record:read_all'],
  'leave': ['leave:request:create', 'leave:request:approve'],
  'wages': ['payroll:records:read_all'],
  'staff': ['people:user:create', 'people:user:update'],
  'expenses': ['expenses:expense:write'],
  'profit': ['items:cost:read'],
  'budgets': ['budgets:budget:read'],
  'reports': ['reports:report:read'],
};

/// The token lives in the phone's secure storage; the rest is not secret.
class SessionStore {
  static const _secure = FlutterSecureStorage();

  static Future<Session?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final token = await _secure.read(key: 'token');
    if (token == null) return null;
    final s = Session(apiBaseUrl, token, prefs.getString('username') ?? '',
        prefs.getString('role') ?? '', allowed: prefs.getStringList('allowed'));
    await s.refreshPermissions(prefs: prefs);
    return s;
  }

  static Future<Session> save(LoginResult login) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('username', login.username);
    await prefs.setString('role', login.role);
    await _secure.write(key: 'token', value: login.token);
    await prefs.remove('allowed'); // never carry the last person's rights over
    final s = Session(apiBaseUrl, login.token, login.username, login.role);
    await s.refreshPermissions(prefs: prefs);
    return s;
  }

  static Future<void> clear() async {
    await _secure.delete(key: 'token');
    await (await SharedPreferences.getInstance()).remove('allowed');
  }
}

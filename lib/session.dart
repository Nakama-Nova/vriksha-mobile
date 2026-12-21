import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'config.dart';
import 'permissions.dart';

/// Who is signed in, and to which server.
class Session {
  Session(this.baseUrl, this.token, this.username, this.role, {this.allowed, this.client});
  final http.Client? client; // tests pass a fake server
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

  ApiClient get api => ApiClient(baseUrl, token: token, onUnauthorized: expire, client: client);

  /// Who the token says is signed in (its `sub`), or null if it cannot be read.
  String? get userId {
    try {
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1])));
      return (jsonDecode(payload) as Map)['sub']?.toString();
    } catch (_) {
      return null;
    }
  }

  /// What the server says this person may do (GET /iam/me, wildcards kept). Null = not known
  /// (an old server, or nothing answered yet): the built-in role table decides.
  List<String>? allowed;

  /// What is granted for single places only (GET /iam/me by_plant_unit), by place id.
  Map<String, List<String>> byPlace = const {};

  /// May this person do [action], e.g. `payroll:payment:create`? Screens ask this, not the
  /// role name, because a role can be custom and its rights can be edited. With a [place],
  /// what was granted for that place counts too.
  bool can(String action, [Object? place]) =>
      permits([...allowed ?? builtinActions[role] ?? const <String>[], ...?byPlace['$place']], action);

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
      byPlace = _places(me['by_plant_unit']);
      await prefs.setString('byPlace', jsonEncode(byPlace));
      if (me['role'] is String && (me['role'] as String).isNotEmpty) role = me['role'] as String;
      await prefs.setStringList('allowed', allowed!);
      await prefs.setString('role', role);
    } on ApiException catch (e) {
      if (e.status == 404) {
        allowed = null;
        byPlace = const {};
        await prefs.remove('allowed');
        await prefs.remove('byPlace');
      }
    } catch (_) {
      // keep what was known (TimeoutException, ClientException, SocketException, etc.)
    }
  }
}

Map<String, List<String>> _places(Object? raw) => {
      if (raw is Map)
        for (final e in raw.entries) '${e.key}': [for (final a in e.value as List) '$a'],
    };

const _navActions = <String, List<String>>{
  'tasks': ['tasks:task:work'],
  'bill': ['sales:sale:create'],
  'till': ['pos:till:open', 'pos:till:manage'],
  'history': ['sales:sale:read'],
  'orders': ['sales:order:read'],
  'estimates': ['sales:estimate:read'],
  'buyers': ['sales:customer:read'],
  'letters': [
    'letters:quotation:issue', 'letters:order_confirmation:issue',
    'letters:purchase_receipt:issue', 'letters:completion_certificate:issue',
  ],
  'journal': ['site:journal:write'],
  'website': ['site:content:manage'],
  'stock': ['items:item:read'],
  'materials': ['inventory:raw_material:read'],
  'purchases': ['purchases:purchase:create', 'finance:ledger:read'], // the accountant looks
  'timber': ['timber:lot:read'],
  'demolition': ['demolition:building:read'],
  'places': ['inventory:stock_location:view'],
  'lab': ['lab:part:read'],
  'production': ['production:job:read'],
  'backup': ['system:backup:read'],
  'restoration': ['restoration:project:access'],
  'designs': ['restoration:project:access'],
  'machines': ['machines:tool:view'],
  'workforce': ['attendance:record:read_own', 'attendance:record:read_all'],
  'leave': ['leave:request:create', 'leave:request:approve'],
  'wages': ['payroll:records:read_all'],
  'labour': ['labour:casual:read'],
  'statutory': ['statutory:payroll:read'],
  'activity': ['activity:log:read'],
  'staff': ['people:user:create', 'people:user:update'],
  'expenses': ['expenses:expense:write', 'expenses:expense:read'],
  'profit': ['items:cost:read'],
  'budgets': ['budgets:budget:read'],
  'accounts': ['finance:ledger:read'],
  'loans': ['finance:ledger:read'],
  'shop': ['system:settings:manage', 'site:content:manage', 'letters:terms:write', 'system:sms:manage', 'sales:online_payments:manage'],
  'roles': ['iam:role:read'],
  'reports': ['reports:report:read'],
};

/// The token lives in the phone's secure storage; the rest is not secret.
class SessionStore {
  static const _secure = FlutterSecureStorage();

  static Future<Session?> load() async {
    final prefs = await SharedPreferences.getInstance();
    String? token;
    try {
      token = await _secure.read(key: 'token');
    } catch (_) {
      token = null;
    }
    if (token == null) return null;
    final s = Session(apiBaseUrl, token, prefs.getString('username') ?? '',
        prefs.getString('role') ?? '', allowed: prefs.getStringList('allowed'));
    s.byPlace = _places(jsonDecode(prefs.getString('byPlace') ?? '{}'));
    await s.refreshPermissions(prefs: prefs);
    return s;
  }

  static Future<Session> save(LoginResult login) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('username', login.username);
    await prefs.setString('role', login.role);
    await keep(login.token, login.refreshToken);
    await prefs.remove('allowed'); // never carry the last person's rights over
    await prefs.remove('byPlace');
    final s = Session(apiBaseUrl, login.token, login.username, login.role);
    await s.refreshPermissions(prefs: prefs);
    return s;
  }

  /// A new sign-in from the server (at login, or after changing the password).
  static Future<void> keep(String token, String? refreshToken) async {
    await _secure.write(key: 'token', value: token);
    if (refreshToken == null) {
      await _secure.delete(key: 'refresh');
    } else {
      await _secure.write(key: 'refresh', value: refreshToken);
    }
  }

  /// Sign out on the server too, so the stored token is worth nothing. Best effort.
  static Future<void> endOnServer({ApiClient? api}) async {
    try {
      final refresh = await _secure.read(key: 'refresh');
      if (refresh != null) await (api ?? ApiClient(apiBaseUrl)).logout(refresh);
    } catch (_) {}
  }

  static Future<void> clear() async {
    await _secure.delete(key: 'token');
    await _secure.delete(key: 'refresh');
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('allowed');
    await prefs.remove('byPlace');
  }
}

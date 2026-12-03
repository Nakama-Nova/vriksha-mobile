import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vriksha_capture/api.dart';
import 'package:vriksha_capture/session.dart';

void main() {
  group('a refused token', () {
    ApiClient client(int status, {String? token = 't', void Function()? onUnauthorized}) => ApiClient(
        'https://shop.test',
        token: token,
        onUnauthorized: onUnauthorized,
        client: MockClient((_) async => http.Response('{"detail":"nope"}', status)));

    test('any authenticated call reports a 401, and only a 401', () async {
      var hits = 0;
      await expectLater(client(401, onUnauthorized: () => hits++).scans(), throwsA(isA<ApiException>()));
      await expectLater(client(403, onUnauthorized: () => hits++).scans(), throwsA(isA<ApiException>()));
      await expectLater(client(500, onUnauthorized: () => hits++).scans(), throwsA(isA<ApiException>()));
      expect(hits, 1);
    });

    test('a wrong password at login is not an expired session', () async {
      var hits = 0;
      await expectLater(
          client(401, token: null, onUnauthorized: () => hits++).login('a', 'b'), throwsA(isA<ApiException>()));
      expect(hits, 0);
    });

    test('the session signs out once, however many calls fail together', () async {
      var out = 0;
      final s = Session('https://shop.test', 't', 'asha', 'owner')..onExpired = () => out++;
      s.expire();
      s.expire();
      s.expire();
      expect(out, 1);
    });
  });

  test('only the owner and artisans can file a scan under a restoration', () {
    Session as(String role) => Session('https://shop.test', 't', 'u', role);
    expect(as('owner').can('restoration:project:access'), isTrue);
    expect(as('artisan').can('restoration:project:access'), isTrue);
    for (final r in ['manager', 'sales', 'achari', 'worker', '']) {
      expect(as(r).can('restoration:project:access'), isFalse, reason: r);
    }
    expect(as('artisan').can('scans:job:process'), isFalse); // an artisan does not pick products
    expect(as('manager').can('scans:job:process'), isTrue);
  });

  group('what the server says a person may do', () {
    Session as(String role, [List<String>? allowed]) =>
        Session('https://shop.test', 't', 'u', role, allowed: allowed);

    test('a custom role sees what its rights give, whatever its name', () {
      final s = as('cashier', ['sales:sale:create', 'sales:sale:read', 'items:item:read']);
      expect({for (final m in ['bill', 'history', 'stock', 'orders', 'wages', 'staff']) if (s.allows(m)) m},
          {'bill', 'history', 'stock'});
      expect(s.allows('home'), isTrue);
    });

    test('what the server says beats the built-in table, and wildcards match', () {
      expect(as('owner', ['items:item:read']).can('payroll:payment:create'), isFalse);
      expect(as('x', ['payroll:*']).can('payroll:payment:create'), isTrue);
      expect(as('x', ['payroll:payment:create']).can('payroll:*'), isTrue); // "any payroll action"
      expect(as('x', ['*']).allows('budgets'), isTrue);
      expect(as('x', const []).can('items:item:read'), isFalse);
    });

    test('with no answer the built-in role decides, and an unknown role gets nothing', () {
      expect(as('sales').can('sales:sale:create'), isTrue);
      expect(as('cashier').can('sales:sale:create'), isFalse);
    });

    test('someone off the attendance desk sees their own pay as "wages"', () {
      expect(as('worker').allows('wages'), isTrue);
      expect(as('sales').allows('wages'), isFalse);
    });

    Future<Session> refreshed(Session s, http.Response Function() answer) async {
      SharedPreferences.setMockInitialValues({});
      await s.refreshPermissions(
          client: ApiClient(s.baseUrl, token: 't', client: MockClient((_) async => answer())));
      return s;
    }

    test('refreshPermissions takes the rights and role the server gives, and remembers them', () async {
      final s = await refreshed(as('worker'),
          () => http.Response('{"role":"cashier","allowed":["sales:sale:*"],"by_plant_unit":{}}', 200));
      expect(s.role, 'cashier');
      expect(s.can('sales:sale:create'), isTrue);
      expect(s.can('items:item:read'), isFalse);
      expect((await SharedPreferences.getInstance()).getStringList('allowed'), ['sales:sale:*']);
    });

    test('an old server (404) means "not known": the role table decides again', () async {
      final s = await refreshed(as('sales', ['x:y:z']), () => http.Response('{"detail":"Not Found"}', 404));
      expect(s.allowed, isNull);
      expect(s.can('sales:sale:create'), isTrue);
    });

    test('no answer keeps what was known', () async {
      final s = await refreshed(as('sales', ['items:item:read']), () => http.Response('oops', 500));
      expect(s.allowed, ['items:item:read']);
    });
  });
}

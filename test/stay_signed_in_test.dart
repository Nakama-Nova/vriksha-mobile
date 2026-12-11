import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vriksha_capture/api.dart';

String token(int secondsLeft, [String tag = 'a']) {
  final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + secondsLeft;
  return 'h.${base64Url.encode(utf8.encode(jsonEncode({'sub': 'u1', 'exp': exp, 't': tag})))}.s';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = FlutterSecureStorage();
  final fresh = token(3600, 'new');

  /// Accepts only the newest token; renews for the refresh token unless [refuse].
  MockClient server(List<String> seen, {bool refuse = false}) => MockClient((r) async {
        if (r.url.path == '/auth/refresh') {
          if (refuse) return http.Response('{}', 401);
          return http.Response(jsonEncode({'access_token': fresh, 'refresh_token': 'r2'}), 200);
        }
        final sent = r.headers['Authorization']!.substring(7);
        seen.add(sent);
        return http.Response('{}', sent == fresh ? 200 : 401);
      });

  test('a token about to run out is renewed before the call', () async {
    final old = token(30);
    FlutterSecureStorage.setMockInitialValues({'token': old, 'refresh': 'r1'});
    final seen = <String>[];
    await ApiClient('https://shop.test', token: old, client: server(seen)).getJson('/x');
    expect(seen, [fresh]);
    expect(await storage.read(key: 'refresh'), 'r2');
  });

  test('a refused token is renewed and the call sent again', () async {
    final old = token(3000);
    FlutterSecureStorage.setMockInitialValues({'token': old, 'refresh': 'r1'});
    final seen = <String>[];
    var signedOut = 0;
    await ApiClient('https://shop.test', token: old, client: server(seen), onUnauthorized: () => signedOut++)
        .postJson('/x', {'a': 1});
    expect(seen, [old, fresh]);
    expect(signedOut, 0);
  });

  test('a refused renewal signs the person out', () async {
    final old = token(3000);
    FlutterSecureStorage.setMockInitialValues({'token': old, 'refresh': 'r1'});
    var signedOut = 0;
    await expectLater(
        ApiClient('https://shop.test', token: old, client: server([], refuse: true), onUnauthorized: () => signedOut++)
            .getJson('/x'),
        throwsA(isA<ApiException>()));
    expect(signedOut, 1);
  });
}

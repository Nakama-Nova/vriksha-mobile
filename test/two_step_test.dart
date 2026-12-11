import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vriksha_capture/api.dart';

void main() {
  test('sign in sends the authenticator code only when there is one', () async {
    final sent = <Map<String, String>>[];
    final api = ApiClient('https://shop.test', client: MockClient((r) async {
      sent.add(r.bodyFields);
      if (r.bodyFields['otp'] == null) {
        return http.Response(jsonEncode({'detail': 'Enter the code from your authenticator app'}), 401);
      }
      return http.Response(jsonEncode({'access_token': 't', 'username': 'asha', 'role': 'owner'}), 200);
    }));
    await expectLater(api.login('asha', 'pw'),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('authenticator app'))));
    expect((await api.login('asha', 'pw', otp: '123456')).token, 't');
    expect(sent[0].containsKey('otp'), isFalse);
    expect(sent[1]['otp'], '123456');
  });
}

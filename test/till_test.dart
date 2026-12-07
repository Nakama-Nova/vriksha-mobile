import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/api.dart';
import 'package:vriksha_capture/screens/till_screen.dart';
import 'package:vriksha_capture/session.dart';

Map<String, Object?> count([Map<String, Object?> over = const {}]) =>
    {for (final d in denominations) d: null, 'total': null, ...over};

const shift = {
  'status': 'open',
  'opened_by': 'u1',
  'report': {
    'sales_count': 2,
    'by_method': [
      {'method': 'cash', 'count': 1, 'net': '500.00'}
    ],
    'expected_cash': '1500.00',
    'cancelled_with_payments': '0.00',
  },
  'movements': [
    {'kind': 'pay_out', 'reason': 'tea', 'amount': '40.00'}
  ],
};

void main() {
  test('counting the drawer: the notes make the total, and a typed total wins', () {
    expect(countTotal({'500': 3, '1': 2}), 1502);
    final v = count({'500': 3, '100': 0});
    expect(tidyClose(v), isNull);
    expect(v['counted_cash'], '1500.00');
    expect(v['count_breakdown'], {'500': 3});

    final typed = count({'500': 3, 'total': 1450.0});
    expect(tidyClose(typed), isNull);
    expect(typed['counted_cash'], '1450.00');
    expect(typed['count_breakdown'], isNull); // it does not add up, so it is not sent

    final empty = count({'total': 0.0});
    expect(tidyClose(empty), isNull); // an empty drawer is a count
    expect(empty['counted_cash'], '0.00');

    expect(tidyClose(count()), 'Count the drawer, or type the total.');
    expect(tidyClose(count({'500': 1.5})), startsWith('₹ 500:'));
    expect(closePreview(count({'500': 3})), 'Counted total ₹1,500.00');
  });

  test('cash in or out needs an amount and a reason', () {
    expect(cashProblem({'amount': 40.0, 'reason': 'tea'}), isNull);
    expect(cashProblem({'amount': null, 'reason': 'tea'}), isNotNull);
    expect(cashProblem({'amount': 40.0, 'reason': 'ab'}), isNotNull);
  });

  test('the X-report keeps the drawer total from a cashier; the Z-report shows the difference', () {
    final blind = reportLines(shift, 'Shop', me: 'u1', showExpected: false);
    expect(blind.first.$2, 'X-REPORT (till open)');
    expect(blind.any((l) => l.$2 == 'Should hold'), isFalse);
    expect(blind, contains(('row', 'Cash (1)', '₹500.00')));
    expect(blind, contains(('row', '- tea', '₹40.00')));
    expect(blind.any((l) => l.$2.endsWith(' by you')), isTrue);

    final z = reportLines({
      ...shift,
      'status': 'closed',
      'expected_cash': '1500.00',
      'counted_cash': '1450.00',
      'variance': '-50.00',
      'close_note': 'short change',
    }, 'Shop', showExpected: false);
    expect(z, contains(('bold', 'Should hold', '₹1,500.00')));
    expect(z, contains(('bold', 'Difference', '-₹50.00')));
    expect(z, contains(('text', 'Note: short change', '')));
  });

  test('the report makes a PDF with the app font', () async {
    final font = File('assets/fonts/Inter.ttf').readAsBytesSync();
    final logo = File('assets/brand/logo.png').readAsBytesSync();
    final pdf = await reportPdf(reportLines(shift, 'Shop'), font.buffer.asByteData(), logo.buffer.asByteData());
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
  });

  test('who may do what at a till', () {
    final sales = Session('https://shop.test', 't', 'u', 'sales');
    expect(sales.allows('till'), isTrue);
    expect(sales.can('pos:till:open'), isTrue);
    expect(sales.can('pos:till:manage'), isFalse);
    expect(sales.can('pos:till:cash_move'), isFalse);
    expect(Session('https://shop.test', 't', 'u', 'manager').can('pos:till:manage'), isTrue);
    expect(Session('https://shop.test', 't', 'u', 'worker').allows('till'), isFalse);
    expect(tillReason(ApiException(403, 'x')), 'You are not allowed to do this at this place.');
    expect(tillReason(ApiException(422, 'Say why in the note.')), 'Say why in the note.');
  });

  test('the signed-in id comes from the token', () {
    final body = base64Url.encode(utf8.encode('{"sub":"u1"}')).replaceAll('=', '');
    expect(Session('https://shop.test', 'h.$body.s', 'u', 'sales').userId, 'u1');
    expect(Session('https://shop.test', 't', 'u', 'sales').userId, isNull);
  });

  test('New Bill reminds about the till it sells into', () {
    final sellers = <Map>[
      {'id': 'a', 'name': 'Shop', 'has_till': true, 'require_till': true},
      {'id': 'b', 'name': 'Yard', 'has_till': false},
    ];
    expect(tillTarget(sellers, 'a', (_) => true)?['name'], 'Shop');
    expect(tillTarget(sellers, 'a', (_) => false), isNull);
    expect(tillTarget(sellers, 'b', (_) => true), isNull);
    expect(tillHintText(sellers.first), 'No till is open at Shop. Bills here are refused until you open it on the Till page.');
  });
}

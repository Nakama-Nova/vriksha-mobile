import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:vriksha_capture/api.dart';
import 'package:vriksha_capture/kit.dart';
import 'package:vriksha_capture/screens/demolition_photos.dart';
import 'package:vriksha_capture/screens/demolition_screen.dart';
import 'package:vriksha_capture/session.dart';
import 'package:vriksha_capture/theme.dart';

const _statement = {
  'building': {'id': 'b', 'code': 'DM-1', 'name': 'Old school', 'client_kind': 'government', 'status': 'working', 'place_id': 'p'},
  'money': {'direction': 'we_pay', 'agreed': '50000', 'paid': '20000', 'payments': 2, 'balance': '30000', 'deposit_held': '5000'},
  'spent': {'by_kind': {'permit': '100', 'load': '900'}, 'labour_days': '3.50', 'labour': '2450', 'total': '3450'},
  'got': [
    {'kind': 'beam', 'wood': 'burma_teak', 'unit': 'pc', 'quantity': '4.000'},
  ],
  'sold': '8000', 'sold_tax': '0', 'yard_estimate': '12000', 'cash_result': '-15450', 'result_with_yard': '-3450',
};

void main() {
  test('the statement reads as on the desktop', () {
    expect(summary(_statement).split('\n'), [
      'Agreed (we pay) ₹50,000.00, paid ₹20,000.00 in 2 payment(s), still due ₹30,000.00. Deposit to get back: ₹5,000.00.',
      'Spent ₹3,450.00: coolies ₹2,450.00 (3.5 days), lorry load ₹900.00, permit ₹100.00.',
      'Got: Burma teak beam 4 pc.',
      'Sold ₹8,000.00, still unsold about ₹12,000.00.',
      'Result so far: -₹15,450.00 in money, -₹3,450.00 counting what is unsold (an estimate).',
    ]);
    expect(soldText({'sold_amount': null}), '');
    expect(soldText({'sold_amount': '900', 'sale_reference': 'R-7', 'weight_kg': '120.000', 'weigh_slip': 'S1'}),
        '₹900.00 (R-7), 120 kg slip S1');
  });

  test('a sale needs its papers, and without a sale the sale fields are cleared', () {
    Map<String, Object?> item(String state) =>
        {'quantity': 2, 'estimated_value': null, 'state': state, 'sold_amount': 900.0, 'sold_on': '2026-03-05', 'sale_reference': null};
    expect(tidy('recovered', item('sold')), 'A sale needs its date, amount and bill or receipt number.');
    final kept = item('in_yard');
    expect(tidy('recovered', kept), isNull);
    expect([kept['quantity'], kept['estimated_value'], kept['sold_amount'], kept['sold_on']], ['2.000', '0', null, null]);
    final byWeight = item('sold')
      ..addAll({'sale_reference': 'R-7', 'sale_basis': 'weight', 'weight_kg': 0});
    expect(tidy('recovered', byWeight), 'Sold by weight: enter the kg from the weighbridge slip.');
  });

  test('trips and depot timber are checked before sending', () {
    expect(tidy('costs', {'amount': 10.0, 'trips': 'two'}), 'Trips is a whole number.');
    final cost = <String, Object?>{'amount': 10.0, 'trips': '3'};
    expect(tidy('costs', cost), isNull);
    expect(cost, {'amount': '10.00', 'trips': 3});

    Map<String, Object?> lot(String form) =>
        {'form': form, 'pieces': 2, 'length_ft': 8, 'width_in': 6, 'thickness_in': null, 'girth_in': 40};
    expect(tidy('depot', lot('sawn')), 'Sawn timber needs its width and thickness.');
    expect(tidy('depot', lot('log')..['pieces'] = 1.5), 'Pieces is a whole number.');
    final log = lot('log');
    expect(tidy('depot', log), isNull);
    expect([log['pieces'], log['length_ft'], log['girth_in'], log['width_in']], [2, '8.00', '40.00', null]);
  });

  test('what is written about a picture', () {
    final photo = {'stage': 'before', 'caption': null, 'created_at': '2026-03-05T10:00:00', 'latitude': null};
    expect(captionOf(photo), 'Before\n2026-03-05');
    expect(placeText(photo), startsWith('No place could be read.'));
    final placed = {...photo, 'caption': 'Front', 'latitude': '13.440123', 'longitude': '79.550456', 'place_from': 'typed'};
    expect(captionOf(placed), 'Front\n2026-03-05  · placed');
    expect(placeText(placed), 'At 13.440123, 79.550456  (typed in)');
    expect('${mapLink('13.440123', '79.550456')}', contains('mlat=13.440123&mlon=79.550456'));
  });

  test('pictures go one by one as a form; a refused one does not stop the others', () async {
    final sent = <http.Request>[];
    final api = ApiClient('https://shop.test', token: 't', client: MockClient((r) async {
      sent.add(r);
      return sent.length == 1 ? http.Response('{"detail": "Too blurred"}', 422) : http.Response('{}', 201);
    }));
    XFile file(String name) => XFile.fromData(utf8.encode('abc'), name: name, path: name, length: 3);
    final refused =
        await sendPictures(api, 'b', [file('one.jpg'), file('note.txt'), file('two.png')], {'stage': 'during', 'caption': null});
    expect(sent.length, 2);
    expect(sent.last.url.path, '/demolition/buildings/b/photos');
    expect(sent.last.headers['Authorization'], 'Bearer t');
    expect(sent.last.body, allOf(contains('name="stage"'), contains('filename="two.png"'), contains('image/png')));
    expect(sent.last.body, isNot(contains('name="caption"')));
    expect(refused.first, 'one.jpg: Too blurred');
    expect(refused.last, startsWith('note.txt: '));
  });

  testWidgets('a form stays open while its check finds something wrong', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, Object?>? got;
    await tester.pumpWidget(MaterialApp(
      theme: brandTheme(),
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () async => got = await showForm(c, 'Cost', const [F('trips', 'Trips')], check: (v) => tidy('costs', v)),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Trips'), 'two');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Trips is a whole number.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Trips'), '2');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(got, {'trips': 2});
  });

  test('the menu and the edit form follow the rights and the building', () {
    final session = Session('https://shop.test', 't', 'u', 'sales', allowed: ['demolition:building:read']);
    expect(session.allows('demolition'), isTrue);
    expect(session.can('demolition:building:write', 'p'), isFalse);
    expect(buildingFields([], _statement['building']! as Map).firstWhere((f) => f.key == 'status').initial, 'working');
  });
}

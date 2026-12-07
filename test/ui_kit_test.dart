import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vriksha_capture/api.dart';
import 'package:vriksha_capture/screens/forgot_password_screen.dart';
import 'package:vriksha_capture/screens/home_screen.dart';
import 'package:vriksha_capture/screens/home_shell.dart';
import 'package:vriksha_capture/session.dart';
import 'package:vriksha_capture/theme.dart';

const _months = [
  {'month': '2025-12', 'sales': '100.00', 'purchases': '10', 'wages': '20', 'expenses': '5', 'profit': '65'},
  {'month': '2026-02', 'sales': '40.00', 'purchases': '90', 'wages': '0', 'expenses': '0', 'profit': '-50'},
];

void main() {
  test('the chart shows six months, with quiet months as zero', () {
    final now = DateTime(2026, 2, 28);
    final sales = monthBars(_months, 'sales', now);
    expect(sales.map((b) => b.$1), ['Sep', 'Oct', 'Nov', 'Dec', 'Jan', 'Feb']);
    expect(sales.map((b) => b.$2), [0, 0, 0, 100, 0, 40]);
    expect(monthBars(_months, 'spending', now)[3].$2, 35);
    expect(monthBars(_months, 'profit', now).last.$2, -50);
  });

  testWidgets('the chart reads this month, and another month when its bar is tapped', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: brandTheme(),
      home: Scaffold(body: MonthChart(_months, now: DateTime(2026, 2, 28))),
    ));
    expect(find.text('₹40.00'), findsOneWidget);
    await tester.tap(find.text('Dec'));
    await tester.pump();
    expect(find.text('₹100.00'), findsOneWidget);
    await tester.tap(find.text('Spending'));
    await tester.pump();
    expect(find.text('₹35.00'), findsOneWidget);
  });

  testWidgets('the quick actions on Home are full-height buttons', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: brandTheme(),
      home: HomeShell(session: Session('https://shop.test', 't', 'u', 'sales'), onSignOut: () {}),
    ));
    final button = find.ancestor(of: find.text('New bill'), matching: find.byType(InkWell)).first;
    expect(tester.getSize(button).height, 52);
  });

  testWidgets('the bottom bar switches screens and More opens the menu', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: brandTheme(),
      home: HomeShell(session: Session('https://shop.test', 't', 'u', 'sales'), onSignOut: () {}),
    ));
    await tester.tap(find.byTooltip('Orders'));
    await tester.pump();
    expect(find.text('Orders'), findsWidgets);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Staff desk · u'), findsOneWidget);
  });

  test('the second step says what is wrong, as on the desktop', () {
    expect(codeProblem('asha', 'ABCD1234', 'LongEnough1', 'LongEnough1'), contains('email'));
    expect(codeProblem('a@x.com', 'AB', 'LongEnough1', 'LongEnough1'), contains('code'));
    expect(codeProblem('a@x.com', 'ABCD1234', 'short', 'short'), contains('8 characters'));
    expect(codeProblem('a@x.com', 'ABCD1234', 'LongEnough1', 'LongEnough2'), contains('do not match'));
    expect(codeProblem('a@x.com', 'ABCD1234', 'LongEnough1', 'LongEnough1'), isNull);
  });

  testWidgets('forgot password: a code is asked for, then the password is set', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seen = <(String, Object?)>[];
    final api = ApiClient('https://shop.test', client: MockClient((r) async {
      seen.add((r.url.path, jsonDecode(r.body)));
      return http.Response('{"message": "ok"}', 200);
    }));
    bool? done;
    await tester.pumpWidget(MaterialApp(
      theme: brandTheme(),
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => done = await Navigator.of(c)
              .push<bool>(MaterialPageRoute(builder: (_) => ForgotPasswordScreen(email: 'asha@x.com', api: api))),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send me a code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Code'), 'ABCD1234');
    await tester.enterText(find.widgetWithText(TextField, 'New password'), 'LongEnough1');
    await tester.enterText(find.widgetWithText(TextField, 'Repeat'), 'LongEnough1');
    await tester.tap(find.text('Set password'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(seen.map((s) => s.$1), ['/auth/password/forgot', '/auth/password/set']);
    expect(seen.last.$2, {'email': 'asha@x.com', 'code': 'ABCD1234', 'new_password': 'LongEnough1'});
  });
}

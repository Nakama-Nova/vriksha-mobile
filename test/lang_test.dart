import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vriksha_capture/kit.dart';
import 'package:vriksha_capture/lang.dart';
import 'package:vriksha_capture/modules.dart';
import 'package:vriksha_capture/screens/home_shell.dart';
import 'package:vriksha_capture/screens/login_screen.dart';
import 'package:vriksha_capture/session.dart';
import 'package:vriksha_capture/theme.dart';

/// Addresses that answer with one record; everything else is a list.
const _records = ['summary', '/auth/me', '/me', '/today', '/profile', '/tax-state', '/sessions/current', 'trial-balance'];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    language = 'en';
    textSize = 1.0;
  });

  test('a phrase follows the chosen language, is remembered, and falls back to English', () async {
    expect('Save'.tr, 'Save');
    SharedPreferences.setMockInitialValues({'language': 'hi', 'textSize': 1.3});
    await loadLanguage();
    expect(textSize, 1.3);
    expect('Save'.tr, 'सहेजें');
    expect('Usual: {0}'.trf(['12']), contains('12'));
    expect('A phrase nobody translated'.tr, 'A phrase nobody translated');
    // the chooser itself must be readable in every language
    for (final phrase in ['Language', 'Text size', 'Language and text size', ...textSizes.values]) {
      expect(phrase.tr, isNot(phrase));
    }
  });

  testWidgets('every screen fits a narrow phone at the largest text size', (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = Session('https://shop.test', 't', 'u', 'owner',
        client: MockClient((r) async => _records.any(r.url.path.contains)
            ? http.Response('{"detail":"Not here"}', 404)
            : http.Response('[]', 200)));

    Widget app(WidgetBuilder screen) => MaterialApp(
          key: UniqueKey(),
          theme: brandTheme(),
          locale: Locale(language),
          supportedLocales: [for (final code in languages.keys) Locale(code)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: scaleText,
          home: AppScope(session: session, onSignOut: () {}, go: (_) {}, menu: () {}, child: Builder(builder: screen)),
        );

    // The fake shop has empty lists and no single records.
    final overflows = <String>[];
    var where = '';
    final report = FlutterError.onError;
    FlutterError.onError = (d) {
      if ('${d.exception}'.contains('overflowed')) overflows.add('$where: ${d.exception} ${d.context} $d');
    };
    textSize = 1.3;
    for (final code in languages.keys) {
      language = code;
      for (final screen in <String, WidgetBuilder>{
        'sign in': (_) => LoginScreen(onSignedIn: (_) {}),
        for (final m in modules) m.id: m.build,
      }.entries) {
        where = '${screen.key} in $code';
        // a screen that cannot read the fake shop's empty answer may throw: not what is tested here
        await runZonedGuarded(() async {
          await tester.pumpWidget(app(screen.value));
          await tester.pump(const Duration(milliseconds: 100));
        }, (_, _) {});
      }
      // the side menu, and the chooser opened from it
      where = 'side menu in $code';
      await runZonedGuarded(() async {
        await tester.pumpWidget(app((_) => HomeShell(session: session, onSignOut: () {})));
        tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
        await tester.pump(const Duration(seconds: 1));
        where = 'chooser in $code';
        showDisplaySettings(tester.element(find.byType(HomeShell)));
        await tester.pump(const Duration(seconds: 1));
      }, (_, _) {});
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1)); // let the screens' timers end
    FlutterError.onError = report;
    while (tester.takeException() != null) {}
    expect(overflows, isEmpty);
  });
}

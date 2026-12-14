import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'background.dart';
import 'push.dart';
import 'screens/login_screen.dart';
import 'screens/home_shell.dart';
import 'session.dart';
import 'theme.dart';
import 'lang.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLanguage();
  // The fonts are SIL Open Font License: list them on the Licences page.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Cormorant Garamond'],
      await rootBundle.loadString('assets/fonts/OFL-CormorantGaramond.txt'),
    );
    yield LicenseEntryWithLineBreaks(
      ['Inter'],
      await rootBundle.loadString('assets/fonts/OFL-Inter.txt'),
    );
  });
  runApp(const CaptureApp());
}

class CaptureApp extends StatelessWidget {
  const CaptureApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Vriksha Desk',
        theme: brandTheme(),
        locale: Locale(language),
        supportedLocales: [for (final code in languages.keys) Locale(code)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: scaleText,
        home: const _Gate(),
      );
}

/// Signed in already? Go to the scans; otherwise ask for the login.
class _Gate extends StatefulWidget {
  const _Gate();
  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  late Future<Session?> _session = SessionStore.load();

  String? _notice; // why the person was signed out, shown on the login screen

  void _signedIn(Session s) => setState(() {
        _notice = null;
        _session = Future.value(s);
      });

  Future<void> _signOut({String? notice}) async {
    try {
      await stopBackgroundChecks(); // nothing is fetched for nobody
      await stopPush((await SessionStore.load())?.api).timeout(const Duration(seconds: 5));
    } catch (_) {}
    await SessionStore.endOnServer();
    await SessionStore.clear();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst); // e.g. the New scan screen
    setState(() {
      _notice = notice;
      _session = Future.value(null);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Session?>(
        future: _session,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          final s = snap.data;
          // Any call refused with 401 (list, poll, upload) lands here, once.
          s?.onExpired ??= () => unawaited(_signOut(notice: 'Your session ended. Please sign in again.'.tr));
          return s == null
              ? LoginScreen(onSignedIn: _signedIn, notice: _notice)
              : HomeShell(session: s, onSignOut: _signOut);
        },
      );
}

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'api.dart';
import 'background.dart';

/// Push: the shop's server sends a message that only says "wake" when there is news, and the
/// phone then asks for it exactly as the 15 minute background round does. Nothing about the
/// shop travels through Google.
///
/// Without android/app/google-services.json there is no Firebase: every call here does
/// nothing and the 15 minute round carries on alone.
@pragma('vm:entry-point')
Future<void> _onWake(RemoteMessage message) async {
  try {
    await checkInBackground();
  } catch (_) {
    // offline or signed out: the background round tries again
  }
}

StreamSubscription<String>? _refresh;

/// Tell the server how to wake this phone. Call once the person is signed in.
Future<void> startPush(ApiClient api) async {
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(_onWake);
    Future<void> register(String token) async => await api.postJson('/notifications/devices', {'token': token});
    await _refresh?.cancel();
    _refresh = FirebaseMessaging.instance.onTokenRefresh.listen((t) => unawaited(register(t).catchError((_) {})));
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) await register(token);
  } catch (_) {
    // not set up, no Google services on the phone, or an older server
  }
}

/// Stop the wakes when the person signs out.
Future<void> stopPush(ApiClient? api) async {
  try {
    await _refresh?.cancel();
    await Firebase.initializeApp();
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null && api != null) await api.postJson('/notifications/devices/remove', {'token': token});
    await FirebaseMessaging.instance.deleteToken(); // the server drops a dead address itself
  } catch (_) {}
}

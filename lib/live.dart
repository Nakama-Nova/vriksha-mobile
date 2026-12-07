/// Live changes, as on the desktop (its services/live_events.py and ui/live.py). GET /events
/// is held open and the server names what changed ("orders", "items", ...), so the open
/// screen can reload at once. No records travel on it; pulling to refresh works as before,
/// so a server without /events loses nothing but speed.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'api.dart';

/// Module id: the topics its screen shows (the desktop's SCREEN_TOPICS). The 3D Lab is not
/// here: its list already asks again every few seconds.
const screenTopics = <String, Set<String>>{
  'home': {'orders', 'sales', 'items', 'raw_materials', 'attendance'},
  'bill': {'items'},
  'till': {'sales'},
  'history': {'sales'},
  'orders': {'orders'},
  'buyers': {'sales'},
  'stock': {'items'},
  'materials': {'raw_materials'},
  'places': {'items', 'raw_materials'},
  'purchases': {'purchases'},
  'workforce': {'attendance'},
  'wages': {'attendance'},
  'profit': {'orders', 'sales', 'purchases'},
  'reports': {'sales', 'items'},
};

/// The topic list of every "ready" and "change" event in a stream of lines.
Stream<List<String>> readTopics(Stream<String> lines) async* {
  var name = '';
  var data = <String>[];
  await for (final line in lines) {
    if (line.isEmpty) {
      // a blank line ends one event
      if (name == 'ready' || name == 'change') {
        final topics = _topicsIn(data.join('\n'));
        if (topics.isNotEmpty) yield topics;
      }
      name = '';
      data = [];
      continue;
    }
    final colon = line.indexOf(':'); // a comment (": ping") has an empty field
    if (colon < 0) continue;
    final field = line.substring(0, colon);
    final value = line.substring(colon + 1).trim();
    if (field == 'event') name = value;
    if (field == 'data') data.add(value);
  }
}

List<String> _topicsIn(String data) {
  try {
    final topics = (jsonDecode(data) as Map)['topics'];
    return topics is List ? [for (final t in topics) '$t'] : const [];
  } catch (_) {
    return const [];
  }
}

/// How long to wait before connecting again, after [failures] short-lived tries.
Duration liveRetry(int? status, int failures) => switch (status) {
      429 => const Duration(seconds: 60), // all the streams the server allows one person
      403 || 404 || 405 => const Duration(minutes: 10), // an older server: look again later
      _ => Duration(seconds: min(2 << min(failures, 10), 60)),
    };

/// Keeps the stream open, connecting again whenever it drops.
class LiveEvents {
  LiveEvents(this.api, this.onTopics, {http.Client Function()? connect}) : _connect = connect ?? http.Client.new;

  final ApiClient api;
  final void Function(List<String> topics) onTopics;
  final http.Client Function() _connect;

  bool _on = false;
  int _run = 0; // an older loop sees a newer number and gives up
  http.Client? _client;
  Timer? _wait;

  void start() {
    if (_on) return;
    _on = true;
    unawaited(_listen(++_run));
  }

  void stop() {
    _on = false;
    _run++;
    _wait?.cancel();
    _client?.close();
  }

  Future<void> _listen(int run) async {
    var failures = 0;
    while (run == _run) {
      int? status;
      final started = DateTime.now();
      final client = _client = _connect(); // its own connection: this one is held open for hours
      final limit = _wait = Timer(const Duration(seconds: 30), client.close); // no answer at all
      try {
        final response = await api.openEvents(client);
        limit.cancel();
        status = response.statusCode;
        if (run != _run) return;
        if (status == 200) {
          // the server pings every 25 s, so a minute of silence is a dead link
          final bytes = response.stream.timeout(const Duration(seconds: 60));
          await for (final topics in readTopics(const LineSplitter().bind(utf8.decoder.bind(bytes)))) {
            if (run != _run) return;
            onTopics(topics);
          }
        } else if (status == 401) {
          api.onUnauthorized?.call();
          return;
        }
      } catch (_) {
        // a dropped link: try again below
      } finally {
        limit.cancel();
        client.close();
      }
      if (run != _run) return;
      if (status == 200 && DateTime.now().difference(started) >= const Duration(seconds: 25)) failures = 0;
      final pause = Completer<void>();
      _wait = Timer(liveRetry(status, failures), pause.complete);
      await pause.future;
      failures++;
    }
  }
}

/// Decides when a screen reloads. Changes that arrive together cause one reload; a screen
/// being typed in, or covered, is reloaded once the person is done; a screen that is not on
/// show is reloaded when it is opened again.
class LiveRefresh {
  LiveRefresh({required this.showing, required this.busy, required this.reload});

  final String Function() showing;
  final bool Function() busy;
  final void Function(String module) reload;

  final _stale = <String>{};
  Timer? _timer;

  void heard(List<String> topics, Iterable<String> opened) {
    _stale.addAll(opened.where((id) => screenTopics[id]?.any(topics.contains) ?? false));
    // not restarted: a busy shop must not put the reload off for ever
    _timer ??= Timer(const Duration(milliseconds: 700), _run);
  }

  /// Another screen is on show now.
  void shown() {
    if (!_stale.contains(showing())) return;
    _timer?.cancel();
    _timer = Timer(Duration.zero, _run);
  }

  void _run() {
    _timer = null;
    final id = showing();
    if (!_stale.contains(id)) return;
    if (busy()) {
      _timer = Timer(const Duration(seconds: 2), _run);
      return;
    }
    _stale.remove(id);
    reload(id);
  }

  void dispose() => _timer?.cancel();
}

/// One screen's "your records changed".
class Pulse extends ChangeNotifier {
  void beat() => notifyListeners();
}

/// Hands a screen its [Pulse]. Pages pushed on top are outside it and are left alone.
class LiveSignal extends InheritedWidget {
  const LiveSignal({super.key, required this.changes, required super.child});
  final Listenable changes;

  static Listenable? of(BuildContext c) => c.getInheritedWidgetOfExactType<LiveSignal>()?.changes;

  @override
  bool updateShouldNotify(LiveSignal old) => changes != old.changes;
}

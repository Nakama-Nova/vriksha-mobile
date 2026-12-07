import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vriksha_capture/api.dart';
import 'package:vriksha_capture/live.dart';
import 'package:vriksha_capture/modules.dart';

const stream = 'event: ready\ndata: {"topics":["orders","items"]}\n\n'
    ': ping\n\n'
    'event: change\ndata: {"topics":["sales"]}\n\n'
    'event: other\ndata: {"topics":["x"]}\n\n'
    'event: change\ndata: not json\n\n';

void main() {
  test('only ready and change events name topics', () async {
    final got = await readTopics(Stream.fromIterable(const LineSplitter().convert(stream))).toList();
    expect(got, [
      ['orders', 'items'],
      ['sales'],
    ]);
  });

  test('the wait grows to a minute; an older server is asked rarely', () {
    expect(liveRetry(null, 0).inSeconds, 2);
    expect(liveRetry(200, 2).inSeconds, 8);
    expect(liveRetry(500, 20).inSeconds, 60);
    expect(liveRetry(429, 0).inSeconds, 60);
    expect(liveRetry(404, 0).inMinutes, 10);
  });

  test('the stream is asked for with the sign-in and its topics are passed on', () async {
    final heard = Completer<List<String>>();
    late http.BaseRequest asked;
    final live = LiveEvents(
      ApiClient('https://shop.test', token: 't'),
      (topics) {
        if (!heard.isCompleted) heard.complete(topics);
      },
      connect: () => MockClient.streaming((request, _) async {
        asked = request;
        return http.StreamedResponse(Stream.value(utf8.encode(stream)), 200);
      }),
    )..start();
    expect(await heard.future, ['orders', 'items']);
    live.stop();
    expect(asked.url.path, '/events');
    expect(asked.headers['Authorization'], 'Bearer t');
  });

  test('every screen with topics is one the app has', () {
    expect(modules.map((m) => m.id).toSet(), containsAll(screenTopics.keys));
  });

  testWidgets('one reload for changes together, held while busy, later for a hidden screen', (tester) async {
    var showing = 'orders';
    var busy = true;
    final reloaded = <String>[];
    final live = LiveRefresh(showing: () => showing, busy: () => busy, reload: reloaded.add);
    const opened = ['orders', 'history', 'letters'];

    live.heard(['orders'], opened);
    live.heard(['sales'], opened);
    await tester.pump(const Duration(seconds: 1));
    expect(reloaded, isEmpty); // something is on top of it

    busy = false;
    await tester.pump(const Duration(seconds: 2));
    expect(reloaded, ['orders']);

    showing = 'history';
    live.shown();
    await tester.pump(const Duration(milliseconds: 10));
    expect(reloaded, ['orders', 'history']);

    live.shown(); // nothing new since
    await tester.pump(const Duration(seconds: 1));
    expect(reloaded, ['orders', 'history']);
    live.dispose();
  });
}

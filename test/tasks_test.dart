import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vriksha_capture/api.dart';
import 'package:vriksha_capture/notices.dart';
import 'package:vriksha_capture/screens/home_shell.dart';
import 'package:vriksha_capture/screens/new_task_screen.dart';
import 'package:vriksha_capture/screens/task_detail_screen.dart';
import 'package:vriksha_capture/screens/tasks_screen.dart';
import 'package:vriksha_capture/session.dart';
import 'package:vriksha_capture/tasks.dart';
import 'package:vriksha_capture/theme.dart';

Map<String, dynamic> card(String id, String status,
        {String kind = 'task', String title = 'Sand the door', String priority = 'normal', bool overdue = false, String? reason}) =>
    {
      'id': id, 'kind': kind, 'number': 'T-$id', 'title': title, 'status': status, 'priority': priority,
      'people': [{'id': 'u1', 'name': 'Asha'}], 'due_date': '2026-12-20', 'overdue': overdue, 'blocked_reason': reason,
    };

Map<String, dynamic> board(List<Map<String, dynamic>> cards) => {
      'columns': [
        for (final s in ['todo', 'in_progress', 'blocked', 'review', 'done'])
          {'status': s, 'cards': cards.where((c) => c['status'] == s).toList()},
      ],
    };

Map<String, dynamic> person(String id, String name, String? boss, {int todo = 0, int blocked = 0, int overdue = 0}) => {
      'user_id': id, 'name': name, 'role': 'achari', 'reports_to_id': boss, 'todo': todo, 'in_progress': 0,
      'blocked': blocked, 'review': 0, 'overdue': overdue, 'done_last_7_days': 2,
    };

/// A fake shop server for the task routes; [seen] collects every request.
class Shop {
  Shop({this.cards = const [], this.team = const []});
  List<Map<String, dynamic>> cards;
  List<Map<String, dynamic>> team;
  final seen = <http.Request>[];
  Map<String, dynamic> detail = {};

  http.Response handle(http.Request r) {
    seen.add(r);
    final p = r.url.path;
    if (p == '/auth/me') return http.Response(jsonEncode({'id': 'me-id'}), 200);
    if (p == '/tasks/board') return http.Response(jsonEncode(board(cards)), 200);
    if (p == '/tasks/summary') return http.Response(jsonEncode(team), 200);
    if (r.method == 'GET' && p.startsWith('/tasks/')) return http.Response(jsonEncode(detail), 200);
    return http.Response('{}', 200);
  }

  Session get session => Session('https://shop.test', 't', 'asha', 'achari', client: MockClient((r) async => handle(r)));
}

Widget app(Widget home) => MaterialApp(theme: brandTheme(), home: home);

void main() {
  group('models', () {
    test('a board is grouped by column and cards know what they are', () {
      final b = TaskBoard.fromJson(board([card('1', 'todo'), card('2', 'done', kind: 'job')]));
      expect(b.cardsIn('todo').single.title, 'Sand the door');
      expect(b.cardsIn('done').single.isJob, isTrue);
      expect(b.cardsIn('blocked'), isEmpty);
      expect(b.isEmpty, isFalse);
      expect(TaskBoard.fromJson(board([])).isEmpty, isTrue);
    });

    test('the next move follows the work', () {
      expect(nextMove('todo')?.status, 'in_progress');
      expect(nextMove('in_progress')?.status, 'review');
      expect(nextMove('blocked')?.label, 'Unblock');
      expect(nextMove('review')?.status, 'done');
      expect(nextMove('done'), isNull);
    });

    test('the team is listed boss first, then those under them', () {
      final rows = [
        person('c', 'Chitra', 'b'),
        person('a', 'Anil', null),
        person('b', 'Bala', 'a'),
        person('d', 'Dev', 'outside'), // their manager is not in the list: starts at the top
      ].map(PersonLoad.fromJson).toList();
      expect(PersonLoad.inOrder(rows).map((e) => '${e.$1.name}:${e.$2}').toList(),
          ['Anil:0', 'Bala:1', 'Chitra:2', 'Dev:0']);
    });

    test('history reads in plain words', () {
      expect(TaskEvent(kind: 'status', createdAt: 'x', actorName: 'Asha', toStatus: 'review').text, 'Asha moved it to In review');
      expect(TaskEvent(kind: 'comment', createdAt: 'x', note: 'Done soon').text, 'Done soon');
      expect(dayText('2026-10-27'), '27 Oct');
      expect(dayText(null), '');
    });

    test('a task notification opens the task', () {
      Notice n(String screen, String? target) => Notice(
          id: '1', kind: 'task_assigned', title: 't', body: '', createdAt: 'x', screen: screen, targetId: target);
      expect(n('tasks', 'abc').payload, 'tasks:abc');
      expect(n('orders', 'abc').payload, 'orders');
      expect(n('tasks', null).payload, 'tasks');
    });
  });

  group('in the app', () {
    test('every built-in role but the accountant has the board', () {
      for (final r in ['owner', 'manager', 'sales', 'achari', 'artisan', 'worker']) {
        expect(Session('https://shop.test', 't', 'u', r).allows('tasks'), isTrue, reason: r);
      }
      expect(Session('https://shop.test', 't', 'u', 'accountant').allows('tasks'), isFalse);
    });

    testWidgets('the bar has a Tasks shortcut that opens My tasks', (tester) async {
      final shop = Shop(cards: [card('1', 'todo')]);
      await tester.pumpWidget(MaterialApp(
        theme: brandTheme(),
        home: HomeShell(session: shop.session, onSignOut: () {}),
      ));
      await tester.tap(find.byTooltip('My tasks'));
      await tester.pumpAndSettle();
      expect(find.text('Sand the door'), findsOneWidget);
    });
  });

  group('api', () {
    test('the board asks for one person, and the summary lists the team', () async {
      final shop = Shop(cards: [card('1', 'todo')], team: [person('u2', 'Ravi', null, todo: 3)]);
      final api = shop.session.api;
      expect(await api.myId(), 'me-id');
      await api.taskBoard(person: 'me-id');
      expect(shop.seen.last.url.queryParameters, {'person': 'me-id'});
      expect((await api.taskSummary()).single.todo, 3);
    });

    test('moving to blocked sends the reason; creating for myself leaves the assignee out', () async {
      final shop = Shop();
      final api = shop.session.api;
      await api.moveTask('t1', 'blocked', blockedReason: 'No paint');
      expect(shop.seen.last.method, 'PATCH');
      expect(jsonDecode(shop.seen.last.body), {'status': 'blocked', 'blocked_reason': 'No paint'});

      await api.createTask(title: 'Polish', priority: 'high', dueDate: '2026-12-20');
      expect(jsonDecode(shop.seen.last.body), {'title': 'Polish', 'priority': 'high', 'due_date': '2026-12-20'});
      await api.createTask(title: 'For Ravi', assigneeId: 'u2');
      expect(jsonDecode(shop.seen.last.body)['assignee_id'], 'u2');
      await api.createTask(title: 'Later', backlog: true);
      expect(jsonDecode(shop.seen.last.body).containsKey('assignee_id'), isTrue); // null = backlog
      expect(jsonDecode(shop.seen.last.body)['assignee_id'], isNull);

      await api.commentOnTask('t1', 'On it');
      expect(shop.seen.last.url.path, '/tasks/t1/comments');
      expect(jsonDecode(shop.seen.last.body), {'note': 'On it'});
    });

    test('a refused move says why', () {
      final api = ApiClient('https://shop.test',
          client: MockClient((_) async => http.Response(jsonEncode({'detail': 'Say why it is blocked'}), 400)));
      expect(() => api.moveTask('t1', 'blocked'),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Say why it is blocked')));
    });
  });

  group('screens', () {
    testWidgets('My tasks groups my cards by column and moves one with a tap', (tester) async {
      final shop = Shop(cards: [
        card('1', 'todo', title: 'Sand the door'),
        card('2', 'blocked', title: 'Paint the arch', reason: 'No paint'),
        card('3', 'in_progress', kind: 'job', title: 'Job J-9'),
      ]);
      await tester.pumpWidget(app(TasksScreen(session: shop.session, onSignOut: () {})));
      await tester.pumpAndSettle();
      expect(shop.seen.any((r) => r.url.path == '/tasks/board' && r.url.queryParameters['person'] == 'me-id'), isTrue);
      expect(find.text('To do'), findsOneWidget);
      expect(find.text('Blocked'), findsOneWidget);
      expect(find.text('In review'), findsNothing); // empty columns are left out
      expect(find.text('No paint'), findsOneWidget);
      expect(find.text('Team'), findsNothing); // nobody reports to me

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      final move = shop.seen.lastWhere((r) => r.method == 'PATCH');
      expect(move.url.path, '/tasks/1');
      expect(jsonDecode(move.body), {'status': 'in_progress'});
    });

    testWidgets('moving to blocked asks for the reason first', (tester) async {
      final shop = Shop(cards: [card('1', 'in_progress')]);
      await tester.pumpWidget(app(TasksScreen(session: shop.session, onSignOut: () {})));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Blocked'));
      await tester.pumpAndSettle();
      expect(find.text('What is stopping it?'), findsOneWidget);
      await tester.tap(find.text('Mark blocked')); // empty reason: nothing is sent
      await tester.pump();
      expect(shop.seen.where((r) => r.method == 'PATCH'), isEmpty);
      await tester.enterText(find.byType(TextField), 'Waiting for brass');
      await tester.tap(find.text('Mark blocked'));
      await tester.pumpAndSettle();
      expect(jsonDecode(shop.seen.lastWhere((r) => r.method == 'PATCH').body),
          {'status': 'blocked', 'blocked_reason': 'Waiting for brass'});
    });

    testWidgets('a workshop job card cannot be moved here', (tester) async {
      final shop = Shop(cards: [card('9', 'todo', kind: 'job', title: 'Job J-9')]);
      await tester.pumpWidget(app(TasksScreen(session: shop.session, onSignOut: () {})));
      await tester.pumpAndSettle();
      expect(find.text('Workshop job'), findsOneWidget);
      expect(find.text('Change it in Production'), findsOneWidget);
      expect(find.text('Start'), findsNothing);
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      await tester.tap(find.text('Job J-9'));
      await tester.pump();
      expect(find.textContaining('Open it in Production'), findsOneWidget);
      expect(shop.seen.any((r) => r.url.path == '/tasks/9'), isFalse); // no task page for a job
    });

    testWidgets('people with reports get a Team view, and a tap opens that person\'s board', (tester) async {
      final shop = Shop(cards: [card('1', 'todo')], team: [
        person('u2', 'Ravi', null, todo: 4, blocked: 1, overdue: 2),
        person('u3', 'Sita', 'u2'),
      ]);
      await tester.pumpWidget(app(TasksScreen(session: shop.session, onSignOut: () {})));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Team'));
      await tester.pumpAndSettle();
      expect(find.text('My team'), findsOneWidget);
      expect(find.text('Ravi'), findsOneWidget);
      expect(find.text('2 overdue'), findsOneWidget);
      expect(find.text('To do 4'), findsOneWidget);
      await tester.tap(find.text('Ravi'));
      await tester.pumpAndSettle();
      expect(shop.seen.any((r) => r.url.path == '/tasks/board' && r.url.queryParameters['person'] == 'u2'), isTrue);
    });

    testWidgets('the task page shows the history and sends a comment', (tester) async {
      final shop = Shop();
      shop.detail = {
        ...card('1', 'review', title: 'Sand the door'),
        'assignee_name': 'Asha', 'can_edit': false, 'description': 'Both sides', 'created_at': '2026-12-01T10:00:00Z',
        'history': [
          {'id': 'e1', 'kind': 'created', 'actor_name': 'Bala', 'created_at': '2026-12-01T10:00:00Z'},
          {'id': 'e2', 'kind': 'comment', 'actor_name': 'Asha', 'note': 'Nearly there', 'created_at': '2026-12-02T10:00:00Z'},
        ],
      };
      await tester.pumpWidget(app(TaskDetailScreen(session: shop.session, taskId: '1', onSignOut: () {})));
      await tester.pumpAndSettle();
      expect(find.text('Sand the door'), findsOneWidget);
      expect(find.text('Both sides'), findsOneWidget);
      expect(find.text('Bala made this task'), findsOneWidget);
      expect(find.text('Asha: Nearly there'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget); // review's next step

      await tester.enterText(find.byType(TextField), 'Thanks');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      final sent = shop.seen.lastWhere((r) => r.url.path == '/tasks/1/comments');
      expect(jsonDecode(sent.body), {'note': 'Thanks'});
    });

    testWidgets('adding a task: a title is needed, and it can go to someone under me', (tester) async {
      final shop = Shop();
      final team = [PersonLoad.fromJson(person('u2', 'Ravi', null))];
      await tester.pumpWidget(app(Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => NewTaskScreen(session: shop.session, team: team))),
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add task'));
      await tester.pump();
      expect(find.text('Give the task a title'), findsOneWidget);
      expect(shop.seen, isEmpty);

      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Fix the lathe');
      await tester.tap(find.text('Me'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ravi').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Urgent'));
      await tester.tap(find.text('Add task'));
      await tester.pumpAndSettle();
      expect(jsonDecode(shop.seen.single.body), {'title': 'Fix the lathe', 'assignee_id': 'u2', 'priority': 'urgent'});
    });
  });
}

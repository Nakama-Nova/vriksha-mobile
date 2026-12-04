import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/activity_screen.dart';
import 'package:vriksha_capture/screens/labour_screen.dart';
import 'package:vriksha_capture/session.dart';

Map row({Map? day}) => {
      'worker': {'id': 'w', 'name': 'Raju', 'day_rate': '700.00', 'is_active': true},
      'day': day,
    };

void main() {
  test('a day pays the rate times the part worked, plus extras', () {
    expect(dayAmount('1.5', '700', '50'), 1100);
    expect(dayAmount('0', '700', '50'), 0); // not marked
  });

  test('only changed, unpaid rows are saved', () {
    final fresh = DayLine(row());
    expect(fresh.changed, isFalse);
    fresh.rate = '800'; // nothing to save until the worker is marked
    expect(fresh.changed, isFalse);
    fresh.portion = '1';
    expect(fresh.changed, isTrue);
    expect(fresh.body('p', '2026-03-05'), {
      'worker_id': 'w',
      'place_id': 'p',
      'work_date': '2026-03-05',
      'portion': '1',
      'rate': '800.00',
      'extra': '0.00',
      'note': null,
    });
    expect(fresh.body('p', '2026-03-05', 'b')['building_id'], 'b');

    final saved = DayLine(row(day: {'portion': '1.00', 'rate': '700.00', 'extra': '0.00'}));
    expect(saved.portion, '1');
    saved.rate = '700';
    expect(saved.changed, isFalse);
    saved.portion = '0'; // taking the mark off is a change
    expect(saved.changed, isTrue);

    final paid = DayLine(row(day: {'portion': '1', 'rate': '700', 'payment_id': 'x'}));
    paid.portion = '2';
    expect(paid.changed, isFalse);
  });

  test('a worker needs a name, a place and a rate', () {
    expect(workerProblem({'name': 'R', 'place_id': 'p', 'day_rate': 700}), 'Enter the name.');
    expect(workerProblem({'name': 'Raju', 'place_id': null, 'day_rate': 700}), 'Add a place first.');
    expect(workerProblem({'name': 'Raju', 'place_id': 'p', 'day_rate': 0}), 'Enter the rate for a day.');
    expect(workerProblem({'name': 'Raju', 'place_id': 'p', 'day_rate': 700}), isNull);
  });

  test('a right given for one place counts only there', () {
    final s = Session('https://shop.test', 't', 'u', 'cashier', allowed: ['labour:casual:read'])
      ..byPlace = {
        'p1': ['labour:casual:pay'],
      };
    expect(s.can('labour:casual:pay'), isFalse);
    expect(s.can('labour:casual:pay', 'p1'), isTrue);
    expect(s.can('labour:casual:pay', 'p2'), isFalse);
    expect(s.can('labour:casual:read', 'p2'), isTrue);
  });

  test('activity lines read as on the desktop', () {
    expect([200, 401, 403, 429, 422, 500].map(resultText),
        ['Done', 'Sign-in refused', 'Not allowed', 'Too many tries', 'Refused', 'Failed']);
    expect(sentText({'name': 'Teak', 'pieces': 4, 'note': '', 'tags': []}), 'name: Teak, pieces: 4');
    expect(sentText(null), '');
    expect(activityTime('2026-03-05T14:07:09'), '05 Mar 14:07:09');
    expect(activityTime('soon'), 'soon');
  });
}

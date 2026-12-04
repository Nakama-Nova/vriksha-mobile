import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/documents_page.dart';
import 'package:vriksha_capture/screens/leave_screen.dart';
import 'package:vriksha_capture/session.dart';

void main() {
  test('balances read as on the desktop', () {
    expect(balanceText({'name': 'Casual', 'left': '8.0', 'yearly_days': '12.0', 'used': '4'}), 'Casual: 8 left of 12');
    expect(balanceText({'name': 'Sick', 'left': '2.5', 'yearly_days': null, 'used': '0'}), 'Sick: 2.5 left');
    expect(balanceText({'name': 'Unpaid', 'left': null, 'used': '2'}), 'Unpaid: no limit (2 taken)');
  });

  test('waiting requests come first, then by the first day', () {
    final rows = sortRequests([
      {'id': 'a', 'status': 'approved', 'from_date': '2026-01-01'},
      {'id': 'b', 'status': 'pending', 'from_date': '2026-03-01'},
      {'id': 'c', 'status': 'pending', 'from_date': '2026-02-01'},
    ]);
    expect(rows.map((r) => r['id']), ['c', 'b', 'a']);
  });

  test('nobody decides their own leave; only the asker cancels', () {
    final r = {'user_id': 'asha', 'status': 'pending'};
    expect(mayDecide(r, 'boss', true), isTrue);
    expect(mayDecide(r, 'boss', false), isFalse);
    expect(mayDecide(r, 'asha', true), isFalse);
    expect(mayDecide({...r, 'status': 'approved'}, 'boss', true), isFalse);
    expect(mayCancel(r, 'asha'), isTrue);
    expect(mayCancel(r, 'boss'), isFalse);
    expect(mayCancel({...r, 'status': 'rejected'}, 'asha'), isFalse);
  });

  test('a request: the dates must be in order, a half day is only for one day', () {
    Map<String, Object?> v(String from, String to, {bool half = false}) =>
        {'leave_type_id': 't', 'from_date': from, 'to_date': to, 'half_day': half, 'reason': null};
    expect(leaveBody(v('2026-05-02', '2026-05-01')), isNull);
    expect(leaveBody(v('2026-05-01', '2026-05-01', half: true))!['half_day'], true);
    expect(leaveBody(v('2026-05-01', '2026-05-02', half: true))!.containsKey('half_day'), isFalse);
    expect(leaveBody(v('2026-05-01', '2026-05-02'))!.containsKey('reason'), isFalse);
  });

  test('documents: only photos and PDFs up to 10 MB', () {
    expect(docType('IMG_1.JPG'), 'image/jpeg');
    expect(checkDocument('a.pdf', 10), isNull);
    expect(checkDocument('a.heic', 10), contains('Only photos'));
    expect(checkDocument('a.png', maxDocBytes + 1), contains('10 MB'));
  });

  test('who sees Leave', () {
    Session s(List<String> allowed) => Session('https://shop.test', 't', 'u', 'x', allowed: allowed);
    expect(s(['leave:request:create']).allows('leave'), isTrue);
    expect(s(['leave:request:approve']).allows('leave'), isTrue);
    expect(s(['items:item:read']).allows('leave'), isFalse);
  });
}

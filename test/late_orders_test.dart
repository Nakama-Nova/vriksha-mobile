import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/orders_screen.dart';

void main() {
  test('late and this week only, soonest first, never delivered', () {
    final today = DateTime(2026, 12, 12);
    Map order(String id, String? date, [String status = 'confirmed']) =>
        {'id': id, 'status': status, 'expected_delivery': date};
    final rows = dueSoon([
      order('A', '2026-12-15'),
      order('B', '2026-12-10'),
      order('C', '2027-01-30'),
      order('D', null),
      order('E', '2026-12-01', 'delivered'),
      order('F', '2026-12-19', 'ready'),
    ], today);
    expect([for (final o in rows) o['id']], ['B', 'A', 'F']);
    expect([for (final n in [-2, -1, 0, 1, 3]) dueWords(n)], ['2 days late', '1 day late', 'today', 'tomorrow', 'in 3 days']);
  });
}

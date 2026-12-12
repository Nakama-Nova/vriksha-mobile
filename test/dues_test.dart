import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/dues.dart';

Map sale(String? id, num total, String day, {String status = 'pending', num? balance}) => {
      'customer_id': id,
      'total_amount': total,
      'balance_due': balance,
      'payment_status': status,
      'created_at': '${day}T10:00:00',
      'invoice_number': 'B-$total',
    };

void main() {
  test('who owes, the longest unpaid first, with paid bills left out', () {
    final dues = duesByCustomer([
      sale('a', 1000, '2026-11-20'),
      sale('c', 900, '2026-10-01', status: 'partial', balance: 500),
      sale('c', 700, '2026-10-02', status: 'paid'),
      sale(null, 70, '2026-10-01'),
    ], DateTime(2026, 11, 24));
    expect(dues['c']!.total, 500);
    expect(dues['c']!.days, 54);
    final rows = owing([{'id': 'a'}, {'id': 'b'}, {'id': 'c'}], dues);
    expect([for (final r in rows) r['id']], ['c', 'a']);
    expect(reminderText('Sita', dues['c']!), contains('₹500.00 is still pending for bill B-900'));
  });
}

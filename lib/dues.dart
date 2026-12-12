import 'kit.dart';

// Who owes the shop money. The same rules as the desktop's services/dues.py.

/// What is still to pay on a bill.
double dueOf(Map s) {
  if (s['order_status'] == 'cancelled' || s['payment_status'] == 'paid') return 0;
  return numOf(s['balance_due'] ?? s['total_amount']).toDouble();
}

class Owed {
  double total = 0;
  int days = 0; // since the oldest unpaid bill
  final bills = <Map>[]; // oldest first
}

/// Unpaid bills by buyer id.
Map<String, Owed> duesByCustomer(List sales, [DateTime? today]) {
  final now = today ?? DateTime.now();
  final out = <String, Owed>{};
  for (final s in sales.cast<Map>()) {
    final due = dueOf(s), id = s['customer_id'];
    if (due <= 0 || id == null) continue;
    final row = out.putIfAbsent('$id', Owed.new);
    row.total += due;
    row.bills.add(s);
  }
  for (final row in out.values) {
    row.bills.sort((a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'));
    final first = row.bills.first;
    final day = DateTime.tryParse('${first['invoice_date'] ?? first['created_at']}'.split('T').first);
    if (day != null) row.days = DateTime(now.year, now.month, now.day).difference(day).inHours ~/ 24;
  }
  return out;
}

/// The buyers who owe money, the longest unpaid first.
List<Map> owing(List customers, Map<String, Owed> dues) => [
      for (final c in customers.cast<Map>())
        if (dues.containsKey('${c['id']}')) c,
    ]..sort((a, b) {
        final x = dues['${a['id']}']!, y = dues['${b['id']}']!;
        return x.days != y.days ? y.days.compareTo(x.days) : y.total.compareTo(x.total);
      });

String reminderText(Object? name, Owed owed) {
  final numbers = [for (final b in owed.bills) if (b['invoice_number'] != null) '${b['invoice_number']}'];
  final listed = numbers.take(5).join(', ') + (numbers.length > 5 ? ' and more' : '');
  return 'Namaste $name, this is a gentle reminder from Vriksha Studios: ${rupees(owed.total)} is still pending'
      '${numbers.isEmpty ? '' : ' for bill $listed'}. Kindly pay when convenient. Thank you.';
}

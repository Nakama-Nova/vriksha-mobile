import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/whatsapp.dart';

void main() {
  const sale = {'invoice_number': 'INV-0007', 'created_at': '2026-12-11T10:00:00', 'total_amount': '9000.00', 'balance_due': '4000.00'};
  const items = [{'item_name': 'Teak Chair', 'quantity': 2, 'total_price': '9000.00'}];

  test('the link opens the buyer\'s chat with the bill typed in', () {
    final link = whatsappLink('98765 43210', billMessage(sale, items, name: 'Ramesh'));
    expect(link.toString(), startsWith('https://wa.me/919876543210?text='));
    final text = link.queryParameters['text']!;
    for (final part in ['Namaste Ramesh', 'Bill INV-0007', 'Teak Chair x 2', 'Total: ₹9,000.00', 'Still to pay: ₹4,000.00']) {
      expect(text, contains(part));
    }
  });

  test('a ready order says so, with what is left to pay', () {
    const order = {'order_number': 'ORD-7', 'status': 'ready', 'customer_name': 'Ramesh', 'final_amount': '9000', 'balance_due': '4000', 'expected_delivery': '2026-12-20'};
    final text = orderMessage(order);
    expect(text, contains('your order ORD-7 is ready'));
    expect(text, contains('Still to pay: ₹4,000.00'));
    expect(text, isNot(contains('Expected by')));
  });

  test('an estimate gives the price and never our cost or profit', () {
    const estimate = {'number': 'EST-3', 'title': 'Teak table', 'party_name': 'Sita', 'total': '23600', 'gst_amount': '3600', 'cost': '15000', 'expected_profit': '5000', 'valid_days': 15};
    final text = estimateMessage(estimate);
    expect(text, contains('Price: ₹23,600.00 (including GST)'));
    expect(text, isNot(contains('15,000')));
    expect(text, isNot(contains('5,000')));
  });

  test('with no number WhatsApp asks whom to send it to', () {
    expect(whatsappLink(null, 'x').toString(), 'https://wa.me/?text=x');
  });
}

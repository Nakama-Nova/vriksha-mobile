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

  test('with no number WhatsApp asks whom to send it to', () {
    expect(whatsappLink(null, 'x').toString(), 'https://wa.me/?text=x');
  });
}

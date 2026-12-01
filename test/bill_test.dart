import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/bill_page.dart';
import 'package:vriksha_capture/screens/history_screen.dart';
import 'package:vriksha_capture/session.dart';

Session as_(String role) => Session('https://shop.test', 't', 'u', role);

void main() {
  test('a return refunds each line\'s share, less its share of the bill discount (the desktop\'s cases)', () {
    final lines = <(Object?, int, int)>[(1000, 2, 1), (500, 1, 0)]; // 1 of 2 chairs back; the lamp stays
    expect(refundEstimate(lines, 0), 500);
    expect(refundEstimate(lines, 150), 450); // 10 % off the whole bill comes off the refund too
    expect(refundEstimate([(1000, 2, 0)], 0), 0);
    expect(refundEstimate([('1180.00', 2, 1)], '0.00'), 590); // the server sends numbers as text
    expect(refundEstimate(const [], 0), 0);
  });

  test('a bill reads Paid, Part paid, Not paid yet, or Cancelled', () {
    expect(payWord({'payment_status': 'paid'}), 'Paid');
    expect(payWord({'payment_status': 'partial'}), 'Part paid');
    expect(payWord({'payment_status': 'pending'}), 'Not paid yet');
    expect(payWord({'payment_status': 'paid', 'order_status': 'cancelled'}), 'Cancelled');
    expect(isCancelled({'order_status': 'completed'}), isFalse);
    expect(isCancelled({}), isFalse);
  });

  test('goods left to return: what was sold less what already came back', () {
    final item = {'id': 'a', 'quantity': 3};
    expect(leftToReturn(item, null), 3);
    expect(leftToReturn(item, {'a': 1}), 2);
    expect(leftToReturn(item, {'a': '3'}), 0);
    expect(leftToReturn(item, {'a': 5}), 0);
    expect(leftToReturn(item, {'b': 2}), 3);
  });

  test('only the methods the server accepts are offered for a payment', () {
    expect(billMethods.map((m) => m.$2), ['cash', 'upi', 'card', 'bank', 'cheque']);
    expect(refundMethods.map((m) => m.$2), [...billMethods.map((m) => m.$2), 'store_credit']);
  });

  test('deleting a bill says what it does, with the amount', () {
    final note = deleteNote({'total_amount': '1180.00'});
    expect(note, contains('1,180'));
    expect(note, contains('goes back to the shelf'));
    expect(note, contains('cannot be undone'));
  });

  test('who may add or take off payments, return goods and delete a bill', () {
    expect(as_('sales').can('sales:payment:add'), isTrue);
    expect(as_('sales').can('sales:payment:void'), isFalse);
    expect(as_('sales').can('sales:sale:return'), isFalse);
    expect(as_('manager').can('sales:payment:void'), isTrue);
    expect(as_('manager').can('sales:sale:return'), isTrue);
    expect(as_('manager').can('sales:sale:delete'), isFalse); // the owner only
    expect(as_('owner').can('sales:sale:delete'), isTrue);
    expect(as_('worker').can('sales:sale:read'), isFalse);
  });
}

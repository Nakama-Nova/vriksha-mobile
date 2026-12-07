// Roles and demolition partners: the rules shared with the desktop.
import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/demolition_screen.dart';
import 'package:vriksha_capture/screens/roles_screen.dart';
import 'package:vriksha_capture/session.dart';

Session as_(String role) => Session('https://shop.test', 't', 'u', role);

void main() {
  test('roles: owner and manager see them, a policy\'s wildcards are expanded', () {
    expect([for (final r in ['owner', 'manager']) as_(r).allows('roles')], everyElement(isTrue));
    expect(as_('sales').allows('roles'), isFalse);
    final policy = {
      'statements': [
        {'effect': 'Allow', 'actions': ['sales:*']}
      ]
    };
    expect(allowedIn(policy, ['sales:sale:read', 'payroll:entry:write']), {'sales:sale:read'});
    expect(groupActions([{'action': 'sales:a'}, {'action': 'items:b'}]).keys, ['items', 'sales']);
  });

  test('partners: profit or loss, and who owes whom', () {
    expect(resultWords('-40000.00'), 'loss ₹40,000.00');
    expect(standing('10000'), 'We owe ₹10,000.00');
    expect(standing('-5'), 'Owes us ₹5.00');
    expect(standing('0.00'), 'Settled');
    expect(termWords({'kind': 'debt', 'share_percent': '0.00'}), 'Debt');
    expect(termWords({'kind': 'invested', 'share_percent': '25.00'}), '25% by money');
  });
}

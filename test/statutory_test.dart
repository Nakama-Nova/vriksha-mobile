import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/places_screen.dart' show placeState;
import 'package:vriksha_capture/screens/statutory_screen.dart';
import 'package:vriksha_capture/session.dart';

const structure = {
  'effective_from': '2026-04-01',
  'basic': '10000.00',
  'da': '2000.00',
  'hra': '4000.00',
  'other_allowance': '2000.00',
  'pf_applicable': true,
  'pf_on_full_wage': false,
  'esi_applicable': true,
  'pt_state': 'Karnataka',
};

const preview = {
  'paid_days': '30',
  'basis_days': 30,
  'earned': {'basic': '10000', 'da': '2000', 'hra': '4000', 'other_allowance': '2000'},
  'gross': '18000',
  'pf': {'wage': '12000', 'employee': '1440', 'employer_eps': '1000', 'employer_epf': '440', 'edli': '60', 'admin': '60'},
  'esi': {'applies': true, 'wage': '18000', 'employee': '135', 'employer': '585'},
  'professional_tax': '0',
  'net_pay': '16425',
  'employer_cost': '20145',
};

void main() {
  test('a new structure starts from the staff form and where they work', () {
    final v = structureStart([], {'pay_type': 'monthly', 'pay_amount': '18001'}, 'Karnataka');
    expect([v['basic'], v['other_allowance'], v['pt_state']], ['9000.50', '9000.50', 'Karnataka']);
    expect(v['pf_applicable'], isTrue);
    final part = structureStart([], {'employment': 'part_time'}, null);
    expect([part['pf_applicable'], part['esi_applicable'], part['basic']], [false, false, null]);
    final kept = structureStart([structure], {'pay_type': 'monthly', 'pay_amount': '99'}, 'Tamil Nadu');
    expect([kept['basic'], kept['pt_state']], ['10000.00', 'Karnataka']);
    expect(structureTotal(structure), 18000);
  });

  test('a structure is sent as the server takes it', () {
    final body = structureBody({
      'basic': 10000.0,
      'da': null,
      'pf_applicable': false,
      'pf_on_full_wage': true,
      'esi_applicable': true,
      'effective_from': '2026-12-01',
    });
    expect([body['basic'], body['da'], body['pf_on_full_wage']], ['10000.00', '0.00', false]);
    expect(structureProblem({'basic': -1.0}), 'Amounts cannot be negative.');
  });

  test("the month's pay reads top to bottom as on the desktop", () {
    final rows = breakdownRows(preview);
    expect(rows.first.$1, 'Paid for 30 of 30 days');
    expect(rows, contains(('PF, employee (on ₹12,000.00)', '- ₹1,440.00', false)));
    expect(rows, contains(('Net pay', '₹16,425.00', true)));
    expect(rows.last, ('Cost to the business', '₹20,145.00', true));
    expect(monthChoices(DateTime(2026, 1, 15), back: 1, ahead: 1),
        [('February 2026', '2026-02-01'), ('January 2026', '2026-01-01'), ('December 2025', '2025-12-01')]);
    expect(monthProblem({'month': '2026-02-01', 'days': 29}), 'Days paid: from 0 to 28.');
    expect(monthProblem({'month': '2026-02-01', 'days': null}), isNull);
  });

  test('joining details are checked before they are sent', () {
    final v = <String, Object?>{'pan': 'abcde1234f', 'ifsc': 'sbin0001234', 'aadhaar_last4': '1234'};
    expect(detailsProblem(v), isNull);
    expect([v['pan'], v['ifsc']], ['ABCDE1234F', 'SBIN0001234']);
    expect(detailsProblem({'aadhaar_last4': '123456789012'}), 'Aadhaar: give only the last 4 digits.');
  });

  test('only changed rates are saved', () {
    const rows = [
      {'key': 'pf.employee_pct', 'value': '12.0000'},
      {'key': 'pf.wage_ceiling', 'value': '15000.0000'},
    ];
    expect(rateChanges(rows, {'pf.employee_pct': 12, 'pf.wage_ceiling': 25000}).$1, {'pf.wage_ceiling': '25000'});
    expect(rateChanges(rows, {'pf.employee_pct': 12, 'pf.wage_ceiling': 15000}).$2, 'Nothing has been changed.');
    expect(rateChanges(rows, {'pf.employee_pct': 101, 'pf.wage_ceiling': 15000}).$2, endsWith('out of range.'));
    expect(rateChanges(rows, {'pf.employee_pct': null, 'pf.wage_ceiling': 15000}).$2, endsWith('type a number.'));
  });

  test('professional tax tables: schedules and slabs', () {
    expect(scheduleIndex(1, []), 0);
    expect(scheduleIndex(6, [1, 8]), 1);
    expect(scheduleIndex(6, [4, 10]), 3);
    expect(slabProblem({'min_amount': 0, 'amount': null}), isNotNull);
    expect(slabRow({'min_amount': 0, 'max_amount': null, 'amount': 200}),
        {'min_amount': '0', 'max_amount': null, 'amount': '200', 'feb_amount': null});
  });

  test('a place saves the typed state, else the picked one; empty clears it', () {
    expect(placeState({'state': 'Karnataka', 'other_state': null}), 'Karnataka');
    expect(placeState({'state': 'Karnataka', 'other_state': ' Kerala '}), 'Kerala');
    expect(placeState({'state': '', 'other_state': null}), '');
  });

  test('statutory pay is for owner, managers and the accountant; only the owner changes rates', () {
    Session as_(String role) => Session('https://shop.test', 't', 'u', role);
    expect(as_('manager').allows('statutory'), isTrue);
    expect(as_('manager').can('statutory:rates:write'), isFalse);
    expect(as_('owner').can('statutory:rates:write'), isTrue);
    expect(as_('accountant').allows('statutory'), isTrue); // the CA checks the figures
    expect(as_('accountant').can('statutory:rates:write'), isFalse);
    for (final r in ['sales', 'achari', 'worker']) {
      expect(as_(r).allows('statutory'), isFalse, reason: r);
    }
  });
}

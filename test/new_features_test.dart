// Loans, accounts, the website journal and demolition agreements: the rules the screens
// share with the desktop.
import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/accounts_screen.dart';
import 'package:vriksha_capture/screens/demolition_agreement.dart';
import 'package:vriksha_capture/screens/journal_screen.dart';
import 'package:vriksha_capture/screens/loans_screen.dart';
import 'package:vriksha_capture/screens/timber_screen.dart';
import 'package:vriksha_capture/session.dart';

Session as_(String role) => Session('https://shop.test', 't', 'u', role);

void main() {
  test('who sees and who may change the new screens', () {
    for (final id in ['accounts', 'loans']) {
      expect([for (final r in ['owner', 'manager', 'accountant']) as_(r).allows(id)], everyElement(isTrue), reason: id);
      expect(as_('sales').allows(id), isFalse, reason: id);
    }
    expect(as_('manager').allows('journal'), isTrue);
    expect(as_('sales').allows('journal'), isFalse);
    for (final right in ['finance:ledger:write', 'site:journal:publish', approveRight]) {
      expect(as_('owner').can(right), isTrue, reason: right);
      expect(as_('manager').can(right), isFalse, reason: right);
    }
    expect(as_('manager').can(signatureRight), isTrue);
  });

  test('loans: the rate in words, what is refused, what is sent', () {
    expect(rateWords({'interest_type': 'none'}), 'No interest');
    expect(rateWords({'interest_type': 'simple', 'rate': '2.000', 'rate_basis': 'per_100_month'}), '₹2 per 100 a month');
    expect(rateWords({'interest_type': 'compound', 'rate': '12.000', 'rate_basis': 'percent_year'}), '12% a year, compound');
    expect(interestText(-50), '₹50.00 paid ahead');

    final now = DateTime(2026, 12, 7);
    final v = <String, Object?>{'lender_name': 'Ravi', 'amount': 1000, 'taken_on': '2026-12-01', 'interest_type': 'none', 'source': 'bank', 'gold_grams': 10};
    expect(loanProblem(v, now), isNull);
    expect(loanProblem({...v, 'taken_on': '2026-12-08'}, now), contains('still to come'));
    expect(loanProblem({...v, 'interest_type': 'simple'}, now), 'Enter the rate.');
    expect(loanProblem({...v, 'interest_type': 'simple', 'rate': 101, 'rate_basis': 'per_100_month'}, now), contains('above 100'));
    expect(loanBody(v)['amount'], '1000.00');
    expect(loanBody(v)['rate'], '0');
    expect(loanBody(v)['months'], isNull);
    expect(loanBody(v)['gold_grams'], isNull);
    expect(loanBody({...v, 'source': 'gold'})['gold_grams'], '10.000');

    final loan = {'owed': '1000.00', 'taken_on': '2026-11-01'};
    final paid = <String, Object?>{'principal': 500, 'interest': 0, 'paid_on': '2026-12-01'};
    expect(repayProblem(paid, loan, now), isNull);
    expect(repayProblem({...paid, 'principal': 0}, loan, now), 'Enter what was paid back.');
    expect(repayProblem({...paid, 'principal': 1001}, loan, now), contains('still owed'));
    expect(repayProblem({...paid, 'paid_on': '2026-10-01'}, loan, now), startsWith('Paid on'));
  });

  test('loans: where the money was used, by area, and no more than is left', () {
    final a = {'used_by_area': {'timber': '200.00', 'demolition': '300.00'}};
    final b = {'used_by_area': {'demolition': '50.00'}};
    expect(usedByArea([a, b]), [('Demolition', 350), ('Timber', 200)]);
    expect(usedByArea([<String, Object?>{}]), isEmpty);

    final now = DateTime(2026, 12, 7);
    final loan = {'unused': '500.00', 'amount': '1000.00', 'taken_on': '2026-11-01'};
    final use = <String, Object?>{'amount': 500, 'used_on': '2026-12-01'};
    expect(useProblem(use, loan, now), isNull);
    expect(useProblem({...use, 'amount': 0}, loan, now), 'Enter the amount.');
    expect(useProblem({...use, 'amount': 501}, loan, now), contains('not yet marked'));
    expect(useProblem({...use, 'used_on': '2026-10-01'}, loan, now), startsWith('Used on'));
  });

  test('accounts: the financial year, and an entry must balance to the paisa', () {
    expect(accountsRange('year', DateTime(2026, 2, 10)), ('2025-04-01', '2026-02-10'));
    expect(accountsRange('year', DateTime(2026, 12, 7)), ('2026-04-01', '2026-12-07'));
    expect(accountsRange('all'), (null, null));
    expect(sourceWords({'source_type': 'order_payment'}), 'Order payment');
    expect(sourceWords({'kind': 'manual'}), 'Typed in');
    expect(ledgerStatus({'agrees': true}, null), ('The ledger agrees with the profit report.', true));
    expect(ledgerStatus({'agrees': false, 'to_post': 2, 'to_reverse': 0}, null).$1, contains('2 records not in the ledger yet'));

    final lines = <Map>[
      {'account': '1000', 'debit': '0.10'},
      {'account': '1010', 'debit': '0.20'},
      {'account': '3000', 'credit': '0.30'},
    ];
    expect(journalPaise(lines), (30, 30));
    expect(journalProblem('Opening cash', lines), isNull);
    expect(journalProblem('Opening cash', lines.sublist(0, 2)), contains('equal'));
    expect(journalProblem('Opening cash', lines, editing: true), contains('why'));
    expect(journalBody('2026-12-07', ' Opening cash ', lines).containsKey('reason'), isFalse);
    expect(journalBody('2026-12-07', 'Opening cash', lines, 'wrong day')['reason'], 'wrong day');
  });

  test('journal: who gets which button, and the preview', () {
    expect(parseTags(' teak, ,doors '), ['teak', 'doors']);
    expect(postState(null), 'New post');

    final draft = {'can_edit': true, 'can_publish': false, 'draft': {}, 'draft_state': 'editing'};
    final manager = postButtons(draft, false);
    expect((manager.submit, manager.publish, manager.delete), (true, false, true));
    final owner = postButtons({...draft, 'can_publish': true, 'draft_state': 'submitted', 'mine': false}, true);
    expect((owner.publish, owner.sendBack, owner.approve, owner.submit), (true, true, true, false));

    expect(previewBlocks('# Head\n\none\ntwo\n- item\n![A door](/p/1.jpg)'), [
      ('heading', 'Head', null),
      ('text', 'one two', null),
      ('item', 'item', null),
      ('picture', 'A door', '/p/1.jpg'),
    ]);
    expect(postLinks('see [here](https://x.test) ![p](/a)'), ['here → https://x.test']);
    expect(altWords('A [old] door'), 'A old door');
  });

  test('agreements: what may be done at each stage', () {
    expect(agreementActions(null, write: true, approve: false), {'start'});
    expect(agreementActions({'status': 'draft'}, write: true, approve: false), {'edit', 'submit', 'pdf', 'delete'});
    expect(agreementActions({'status': 'pending'}, write: true, approve: true), {'edit', 'approve', 'pdf', 'cancel'});
    expect(agreementActions({'status': 'approved', 'signed_files': []}, write: true, approve: true), {'pdf', 'upload', 'reopen', 'cancel'});
    expect(agreementStatus({'number': 'AG-1', 'status': 'draft'}), 'AG-1  ·  Draft');
    expect(wordingProblem('ab', 'x' * 30), contains('heading'));
    expect(wordingProblem('Deed', 'short'), contains('wording'));
    expect(wordingProblem('Deed', 'x' * 30), isNull);
  });

  test('printing the timber stock carries the filters on screen', () {
    expect(stockPdfPath('in_stock'), '/timber/lots.pdf?status=in_stock');
    final uri = Uri.parse(stockPdfPath('in_stock', yard: 'y1', code: 'T 1'));
    expect(uri.queryParameters, {'status': 'in_stock', 'place_id': 'y1', 'q': 'T 1'});
  });
}

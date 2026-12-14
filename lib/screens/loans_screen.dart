import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'places_screen.dart' show qtyText;
import '../lang.dart';

// Money borrowed (backend /finance/loans): from relatives and friends, against gold, from a bank
// or a financier; its interest, paying it back, and where the money was used. The server counts
// the interest; where it was used is only noted on the loan and adds nothing to the books. As the
// desktop's ui/loans_screen.py.

List<(String, Object?)> get loanSources => <(String, Object?)>[
  ('Relative'.tr, 'relative'),
  ('Friend'.tr, 'friend'),
  ('Gold loan'.tr, 'gold'),
  ('Bank'.tr, 'bank'),
  ('Financier'.tr, 'finance'),
  ('Other'.tr, 'other'),
];
List<(String, Object?)> get _interestKinds => <(String, Object?)>[('No interest'.tr, 'none'), ('Simple interest'.tr, 'simple'), ('Compound interest'.tr, 'compound')];
List<(String, Object?)> get _basis => <(String, Object?)>[('Rupees per 100 a month'.tr, 'per_100_month'), ('Percent a year'.tr, 'percent_year')];
List<(String, Object?)> get _compound => <(String, Object?)>[('Every month'.tr, 1), ('Every 3 months'.tr, 3), ('Every 6 months'.tr, 6), ('Every year'.tr, 12)];
List<(String, Object?)> get payMethods => <(String, Object?)>[('Cash'.tr, 'cash'), ('UPI'.tr, 'upi'), ('Bank'.tr, 'bank'), ('Cheque'.tr, 'cheque')];
List<(String, Object?)> get loanAreas => <(String, Object?)>[
  ('Demolition'.tr, 'demolition'),
  ('Timber'.tr, 'timber'),
  ('Wood carving, arts and crafts'.tr, 'carving'),
  ('Furniture and shop'.tr, 'furniture'),
  ('Other'.tr, 'other'),
];

const _write = 'finance:ledger:write'; // whoever reads the ledger reads loans; only this records them

String choiceLabel(List<(String, Object?)> choices, Object? value) =>
    choices.firstWhere((c) => c.$2 == value, orElse: () => ('${value ?? ''}', value)).$1;

/// The rate the way people say it.
String rateWords(Map loan) {
  if ((loan['interest_type'] ?? 'none') == 'none') return 'No interest'.tr;
  final rate = qtyText(loan['rate']);
  final words = loan['rate_basis'] == 'per_100_month' ? '₹{0} per 100 a month'.trf([rate]) : '{0}% a year'.trf([rate]);
  return loan['interest_type'] == 'compound' ? '{0}, compound'.trf([words]) : words;
}

String interestText(Object? value) => numOf(value) < 0 ? '{0} paid ahead'.trf([rupees(-numOf(value))]) : rupees(value);

/// What is wrong with the loan form, or null.
String? loanProblem(Map<String, Object?> v, [DateTime? now]) {
  if ('${v['lender_name'] ?? ''}'.trim().length < 2) return 'Enter who the money is from.'.tr;
  if (numOf(v['amount']) <= 0) return 'Enter the amount.'.tr;
  if ('${v['taken_on']}'.compareTo(isoDate(now ?? DateTime.now())) > 0) return 'It cannot be taken on a day still to come.'.tr;
  final months = numOf(v['months']);
  if (months != months.round() || months < 0 || months > 600) return 'Months: a whole number up to 600, or empty.'.tr;
  if (v['interest_type'] == 'none') return null;
  final rate = numOf(v['rate']);
  if (rate <= 0) return 'Enter the rate.'.tr;
  if (v['rate_basis'] == 'per_100_month' && rate > 100) return 'Rupees per 100 a month cannot be above 100.'.tr;
  if (rate > 1200) return 'That rate is too high to be right.'.tr;
  return null;
}

/// The terms alone: what a quote is asked with.
Map<String, Object?> loanTerms(Map<String, Object?> v) {
  final months = numOf(v['months']).round();
  return {
    'amount': numOf(v['amount']).toStringAsFixed(2),
    'interest_type': v['interest_type'],
    'rate': v['interest_type'] == 'none' ? '0' : numOf(v['rate']).toStringAsFixed(3),
    'rate_basis': v['rate_basis'],
    'compound_every': v['compound_every'],
    'months': months == 0 ? null : months,
    'taken_on': v['taken_on'],
  };
}

/// The whole loan, for a new one or a corrected one.
Map<String, Object?> loanBody(Map<String, Object?> v) {
  final grams = numOf(v['gold_grams']);
  return {
    ...loanTerms(v),
    'lender_name': '${v['lender_name']}'.trim(),
    'source': v['source'],
    'method': v['method'],
    'gold_grams': v['source'] == 'gold' && grams > 0 ? grams.toStringAsFixed(3) : null,
    'reference': v['reference'],
    'note': v['note'],
  };
}

String quoteWords(Map q) => 'By {0}: interest {1}, '
    '{2} to pay back ({3} in the first month).'.trf([showDate(q['due_on']), rupees(q['interest']), rupees(q['total']), rupees(q['interest_a_month'])]);

String? repayProblem(Map<String, Object?> v, Map loan, [DateTime? now]) {
  final principal = numOf(v['principal']), interest = numOf(v['interest']);
  if (principal < 0 || interest < 0) return 'Amounts cannot be negative.'.tr;
  if (principal == 0 && interest == 0) return 'Enter what was paid back.'.tr;
  if (principal > numOf(loan['owed']) + 0.004) return 'Only {0} of the principal is still owed.'.trf([rupees(loan['owed'])]);
  final day = '${v['paid_on']}';
  if (day.compareTo('${loan['taken_on']}') < 0 || day.compareTo(isoDate(now ?? DateTime.now())) > 0) {
    return 'Paid on: a day from {0} to today.'.trf([showDate(loan['taken_on'])]);
  }
  return null;
}

/// (area, amount) used from these loans, in the order of [loanAreas]; unused areas left out.
List<(String, num)> usedByArea(Iterable<Map> loans) => [
      for (final a in loanAreas)
        (a.$1, loans.fold<num>(0, (t, x) => t + numOf((x['used_by_area'] as Map?)?[a.$2]))),
    ].where((e) => e.$2 != 0).toList();

String? useProblem(Map<String, Object?> v, Map loan, [DateTime? now]) {
  final amount = numOf(v['amount']);
  if (amount <= 0) return 'Enter the amount.'.tr;
  if (amount > numOf(loan['unused']) + 0.004) return 'Only {0} of this loan is not yet marked.'.trf([rupees(loan['unused'])]);
  final day = '${v['used_on']}';
  if (day.compareTo('${loan['taken_on']}') < 0 || day.compareTo(isoDate(now ?? DateTime.now())) > 0) {
    return 'Used on: a day from {0} to today.'.trf([showDate(loan['taken_on'])]);
  }
  return null;
}

/// Note where part of a loan went.
Future<bool> _addUse(BuildContext c, Map loan) => formUntilSaved(
      c,
      'Where the money was used'.tr,
      {'used_on': isoDate(DateTime.now()), 'area': 'demolition'},
      (v) => [
        F('area', 'Used for'.tr, kind: K.choice, choices: loanAreas, initial: v['area']),
        F('amount', 'Amount'.tr, kind: K.money, initial: v['amount'], required: true),
        F('used_on', 'Used on'.tr, kind: K.date, initial: v['used_on']),
        F('note', 'Note'.tr, initial: v['note'], hint: 'What was bought or done'.tr),
      ],
      (api, v) async {
        await api.postJson('/finance/loans/${loan['id']}/uses', {
          'area': v['area'],
          'amount': numOf(v['amount']).toStringAsFixed(2),
          'used_on': v['used_on'],
          'note': v['note'],
        });
        return true;
      },
      about: '{0}: {1} of {2} is not yet marked.'.trf([loan['lender_name'], rupees(loan['unused']), rupees(loan['amount'])]),
      check: (v) => useProblem(v, loan),
    );

List<F> _loanFields(Map<String, Object?> v) {
  bool withInterest(Map<String, Object?> now) => now['interest_type'] != 'none';
  return [
    F('lender_name', 'From'.tr, initial: v['lender_name'], required: true, hint: 'Who the money is from'.tr),
    F('source', 'Kind'.tr, kind: K.choice, choices: loanSources, initial: v['source'] ?? 'relative'),
    F('taken_on', 'Taken on'.tr, kind: K.date, initial: v['taken_on']),
    F('amount', 'Amount'.tr, kind: K.money, initial: v['amount'], required: true),
    F('method', 'Received by'.tr, kind: K.choice, choices: payMethods, initial: v['method'] ?? 'cash'),
    F('interest_type', 'Interest'.tr, kind: K.choice, choices: _interestKinds, initial: v['interest_type'] ?? 'none'),
    F('rate', 'Rate'.tr, kind: K.number, initial: v['rate'] == null || numOf(v['rate']) == 0 ? null : qtyText(v['rate']), when: withInterest),
    F('rate_basis', 'Rate is'.tr, kind: K.choice, choices: _basis, initial: v['rate_basis'] ?? 'per_100_month', when: withInterest),
    F('compound_every', 'Added to the loan'.tr,
        kind: K.choice, choices: _compound, initial: v['compound_every'] ?? 12, when: (now) => now['interest_type'] == 'compound'),
    F('months', 'Held for (months)'.tr, kind: K.number, initial: v['months'], hint: 'Empty if not decided'.tr),
    F('gold_grams', 'Gold pledged (grams)'.tr,
        kind: K.number,
        initial: v['gold_grams'] == null ? null : qtyText(v['gold_grams']),
        when: (now) => now['source'] == 'gold'),
    F('reference', 'Receipt number'.tr, initial: v['reference'], hint: 'Pledge receipt or loan number'.tr),
    F('note', 'Note'.tr, initial: v['note'], hint: 'What the money is for'.tr),
  ];
}

/// Add a loan, or correct [loan]. With a term given, what it will cost is shown before saving.
Future<bool> _loanForm(BuildContext c, [Map? loan]) => formUntilSaved(
      c,
      loan == null ? 'Money borrowed'.tr : 'Correct the loan'.tr,
      loan == null ? {} : Map<String, Object?>.from(loan),
      _loanFields,
      (api, v) async {
        if (numOf(v['months']) > 0) {
          final q = await api.postJson('/finance/loans/quote', loanTerms(v)) as Map;
          if (!c.mounted || !await confirm(c, 'Save this loan?'.tr, quoteWords(q), ok: 'Save'.tr)) return false;
        }
        if (loan == null) {
          await api.postJson('/finance/loans', loanBody(v));
        } else {
          await api.putJson('/finance/loans/${loan['id']}', loanBody(v));
        }
        return true;
      },
      check: loanProblem,
    );

/// Pay back. The interest offered follows the day paid, unless something else was typed.
Future<bool> _repay(BuildContext c, Map loan) async {
  var asOf = isoDate(DateTime.now());
  var due = numOf(loan['interest_due']);
  var offered = due > 0 ? due : 0;
  return formUntilSaved(
    c,
    'Pay back'.tr,
    {'paid_on': asOf, 'interest': offered, 'method': 'cash'},
    (v) => [
      F('paid_on', 'Paid on'.tr, kind: K.date, initial: v['paid_on']),
      F('principal', 'Principal paid'.tr, kind: K.money, initial: v['principal']),
      F('interest', 'Interest paid (due {0})'.trf([interestText(due)]), kind: K.money, initial: v['interest']),
      F('method', 'Paid by'.tr, kind: K.choice, choices: payMethods, initial: v['method']),
      F('note', 'Note'.tr, initial: v['note']),
    ],
    (api, v) async {
      if (v['paid_on'] != asOf) {
        final rows = await api.getJson('/finance/loans', {'as_of': '${v['paid_on']}'}) as List;
        final row = rows.firstWhere((x) => x['id'] == loan['id'], orElse: () => loan) as Map;
        final untouched = numOf(v['interest']) == offered;
        asOf = '${v['paid_on']}';
        due = numOf(row['interest_due']);
        offered = due > 0 ? due : 0;
        if (untouched) v['interest'] = offered;
        if (c.mounted) snack(c, 'Interest due on {0}: {1}. Check and save.'.trf([showDate(asOf), interestText(due)]));
        return false;
      }
      await api.postJson('/finance/loans/${loan['id']}/repayments', {
        'paid_on': v['paid_on'],
        'principal': numOf(v['principal']).toStringAsFixed(2),
        'interest': numOf(v['interest']).toStringAsFixed(2),
        'method': v['method'],
        'note': v['note'],
      });
      return true;
    },
    about: '{0}: {1} of the principal still owed. {2}.'.trf([loan['lender_name'], rupees(loan['owed']), rateWords(loan)]),
    check: (v) => repayProblem(v, loan),
  );
}

Future<List> _loans(ApiClient api) async => await api.getJson('/finance/loans') as List;

class LoansScreen extends StatefulWidget {
  const LoansScreen({super.key});

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  int _round = 0;

  void _reload() {
    if (mounted) setState(() => _round++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Loans'.tr,
        subtitle: 'Money borrowed and what it costs'.tr,
        fab: AppScope.of(context).session.can(_write)
            ? addFab('Add loan'.tr, () async {
                if (await _loanForm(context)) _reload();
              })
            : null,
        body: Loader<List>(
          key: ValueKey(_round),
          load: _loans,
          builder: (c, loans, _) {
            num sum(String key) => loans.fold<num>(0, (a, x) => a + numOf(x[key]));
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              hint('As of today. Tap a loan to pay it back, see its payments or note where its money went.'.tr),
              gap(),
              if (loans.isEmpty)
                Text('No loans recorded.'.tr, style: TextStyle(color: textMuted))
              else
                metricGrid([
                  Metric('Principal owed'.tr, rupees(sum('owed'))),
                  Metric('With interest'.tr, rupees(sum('total_due'))),
                  Metric('Interest a month now'.tr, rupees(sum('interest_a_month'))),
                ]),
              if (loans.isNotEmpty) ...[
                heading('Money used for'.tr),
                for (final (area, amount) in usedByArea(loans.cast<Map>())) kv(area, rupees(amount)),
                kv('Not yet marked'.tr, rupees(sum('unused'))),
              ],
              gap(),
              for (final x in loans.cast<Map>())
                RowCard(
                  title: '${x['lender_name']}',
                  lines: [
                    '${choiceLabel(loanSources, x['source'])} · ${rateWords(x)}',
                    'Taken {0}{1}'.trf([showDate(x['taken_on']), x['due_on'] == null ? '' : ' · pay by {0}'.trf([showDate(x['due_on'])])]),
                    'Principal {0} · interest {1}'.trf([rupees(x['owed']), interestText(x['interest_due'])]),
                    for (final (area, amount) in usedByArea([x])) '$area ${rupees(amount)}',
                  ],
                  trailing: Text(rupees(x['total_due']), style: const TextStyle(fontWeight: FontWeight.w600)),
                  onTap: () async {
                    await pushScoped(c, LoanPage('${x['id']}'));
                    _reload();
                  },
                ),
            ]);
          },
        ),
      );
}

/// One loan's terms, where its money was used and what has been paid on it; wrong entries are
/// undone here.
class LoanPage extends StatefulWidget {
  const LoanPage(this.id, {super.key});
  final String id;

  @override
  State<LoanPage> createState() => _LoanPageState();
}

class _LoanPageState extends State<LoanPage> {
  int _round = 0;

  void _reload() {
    if (mounted) setState(() => _round++);
  }

  Future<void> _delete(Map loan) async {
    if ((loan['repayments'] as List? ?? const []).isNotEmpty) {
      return snack(context, 'This loan has payments. Undo them first.'.tr);
    }
    final why = await askWhy(context, 'Delete loan'.tr, 'Why delete the loan of {0} from {1}?'.trf([rupees(loan['amount']), loan['lender_name']]));
    if (why == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () => api.postJson('/finance/loans/${loan['id']}/void', {'reason': why}), done: 'Deleted'.tr) && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _undoPayment(Map p) async {
    final why = await askWhy(context, 'Undo payment'.tr, 'Why undo the payment of {0}?'.trf([showDate(p['paid_on'])]));
    if (why == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    await guard(context, () => api.postJson('/finance/loans/repayments/${p['id']}/void', {'reason': why}), done: 'Undone'.tr);
    _reload();
  }

  Future<void> _undoUse(Map u) async {
    final why = await askWhy(context, 'Undo use'.tr, 'Why undo {0} used on {1}?'.trf([rupees(u['amount']), showDate(u['used_on'])]));
    if (why == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    await guard(context, () => api.postJson('/finance/loans/uses/${u['id']}/void', {'reason': why}), done: 'Undone'.tr);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final mayWrite = AppScope.of(context).session.can(_write);
    return Screen(
      title: 'Loan'.tr,
      body: Loader<Map>(
        key: ValueKey(_round),
        load: (api) async => (await _loans(api)).cast<Map>().firstWhere((x) => x['id'] == widget.id,
            orElse: () => throw ApiException(404, 'This loan is no longer there.'.tr)),
        builder: (c, loan, _) {
          final paid = (loan['repayments'] as List? ?? const []).cast<Map>();
          final uses = (loan['uses'] as List? ?? const []).cast<Map>();
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text('${loan['lender_name']}', style: serif(24)),
            gap(),
            kv('Borrowed'.tr, '{0} on {1}'.trf([rupees(loan['amount']), showDate(loan['taken_on'])])),
            kv('Interest'.tr, rateWords(loan)),
            kv('Principal owed today'.tr, rupees(loan['owed'])),
            kv('Interest due today'.tr, interestText(loan['interest_due'])),
            kv('Total due'.tr, rupees(loan['total_due'])),
            if (loan['due_on'] != null) ...[
              kv('Due'.tr, showDate(loan['due_on'])),
              kv('Interest if held to then'.tr, rupees(loan['interest_for_term'])),
            ],
            if (loan['gold_grams'] != null) kv('Gold pledged'.tr, '${qtyText(loan['gold_grams'])} g'),
            if (loan['reference'] != null) kv('Receipt'.tr, '${loan['reference']}'),
            if (loan['note'] != null) ...[gap(), hint('${loan['note']}')],
            if (mayWrite) ...[
              gap(14),
              if (numOf(loan['total_due']) > 0)
                FilledButton(
                  onPressed: () async {
                    if (await _repay(c, loan)) _reload();
                  },
                  child: Text('Pay back'.tr),
                ),
              gap(),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      if (await _loanForm(c, loan)) _reload();
                    },
                    child: Text('Edit'.tr),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: OutlinedButton(onPressed: () => _delete(loan), child: Text('Delete'.tr))),
              ]),
            ],
            heading('Where it was used'.tr),
            for (final (area, amount) in usedByArea([loan])) kv(area, rupees(amount)),
            kv('Not yet marked'.tr, rupees(loan['unused'])),
            if (mayWrite && numOf(loan['unused']) > 0) ...[
              gap(),
              OutlinedButton(
                onPressed: () async {
                  if (await _addUse(c, loan)) _reload();
                },
                child: Text('Add use'.tr),
              ),
            ],
            for (final u in uses)
              RowCard(
                title: '${choiceLabel(loanAreas, u['area'])} · ${rupees(u['amount'])}',
                lines: [
                  '${showDate(u['used_on'])}${u['note'] == null ? '' : ' · ${u['note']}'}',
                  if (mayWrite) 'Tap to undo'.tr,
                ],
                onTap: mayWrite ? () => _undoUse(u) : null,
              ),
            heading('Payments'.tr),
            if (paid.isEmpty) hint('Nothing paid back yet.'.tr),
            for (final p in paid)
              RowCard(
                title: showDate(p['paid_on']),
                lines: [
                  'Principal {0} · interest {1}'.trf([rupees(p['principal']), rupees(p['interest'])]),
                  '${choiceLabel(payMethods, p['method'])}${p['note'] == null ? '' : ' · ${p['note']}'}',
                  if (mayWrite) 'Tap to undo'.tr,
                ],
                onTap: mayWrite ? () => _undoPayment(p) : null,
              ),
          ]);
        },
      ),
    );
  }
}

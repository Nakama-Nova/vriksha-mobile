import 'package:flutter/material.dart';

import '../kit.dart';
import '../theme.dart';
import 'expenses_screen.dart' show payMethods, methodWord;
import 'staff_screen.dart' show roleWords;
import '../lang.dart';

String _name(Map p) => '${p['full_name'] ?? p['username'] ?? '?'}';

List<(String, Object?)> get _kinds => <(String, Object?)>[
  ('Piece or job work'.tr, 'piece'),
  ('Overtime hours'.tr, 'overtime'),
  ('Bonus'.tr, 'bonus'),
];
Map<String, String> get _kindWords => {'piece': 'Piece work'.tr, 'overtime': 'Overtime'.tr, 'bonus': 'Bonus'.tr};

/// Wages: what each person is owed and pay-outs (owner and manager); everyone else
/// sees only their own balance and pay-outs.
class WagesScreen extends StatefulWidget {
  const WagesScreen({super.key});
  @override
  State<WagesScreen> createState() => _WagesScreenState();
}

class _WagesScreenState extends State<WagesScreen> {
  int _gen = 0;
  List _people = [];

  Future<void> _post(String path, Map<String, Object?> body, String done) async {
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.postJson(path, body), done: done)) setState(() => _gen++);
  }

  Future<void> _work(Map? p) async {
    final v = await showForm(context, 'Add work or bonus'.tr, [
      F('user_id', 'Who'.tr, kind: K.choice, required: true, initial: p?['user_id'], choices: [
        for (final x in _people) (_name(x), x['user_id']),
      ]),
      F('kind', 'What for'.tr, kind: K.choice, required: true, initial: 'piece', choices: _kinds),
      F('work_date', 'Date'.tr, kind: K.date),
      F('description', 'Details'.tr, required: true, hint: 'e.g. Carved Ganesha panel'.tr),
      F('quantity', 'Pieces or hours (not for a bonus)'.tr, kind: K.number, initial: 1),
      F('rate', 'Rate per piece or hour, or the bonus amount'.tr, kind: K.money, hint: 'overtime: leave blank for their usual rate'.tr),
    ], ok: 'Add'.tr);
    if (v == null || !mounted) return;
    final bonus = v['kind'] == 'bonus';
    if (v['rate'] == null && v['kind'] != 'overtime') return snack(context, 'Enter the rate (or the bonus amount).'.tr);
    await _post('/payroll/work-entries', {
      'user_id': v['user_id'],
      'work_date': v['work_date'],
      'kind': v['kind'],
      'description': v['description'],
      'quantity': bonus ? 1 : (v['quantity'] ?? 1),
      'rate': v['rate'],
    }, 'Added'.tr);
  }

  Future<void> _advance(Map? p) async {
    final v = await showForm(context, 'Advance'.tr, [
      F('user_id', 'Who'.tr, kind: K.choice, required: true, initial: p?['user_id'], choices: [
        for (final x in _people) (_name(x), x['user_id']),
      ]),
      F('kind', 'What'.tr, kind: K.choice, initial: 'advance', choices: [
        ('Give an advance'.tr, 'advance'),
        ('They paid some back'.tr, 'recovery'),
      ]),
      F('given_on', 'Date'.tr, kind: K.date),
      F('amount', 'Amount'.tr, kind: K.money, required: true),
      F('notes', 'Note'.tr, hint: 'optional, e.g. for hospital'.tr),
    ]);
    if (v == null) return;
    await _post('/payroll/advances', v, 'Saved'.tr);
  }

  Future<void> _pay(Map p) async {
    final owes = numOf(p['advance_balance']), due = numOf(p['owed_gross']);
    final v = await showForm(
        context,
        'Pay {0}'.trf([_name(p)]),
        [
          F('through', 'Pay everything up to'.tr, kind: K.date),
          if (owes > 0) F('deduction', 'Take back from advance (they owe {0})'.trf([rupees(owes)]), kind: K.money),
          F('method', 'How paid'.tr, kind: K.choice, initial: 'cash', choices: payMethods),
          F('reference', 'Reference'.tr, hint: 'UPI or cheque number (optional)'.tr),
        ],
        ok: 'Pay now'.tr);
    if (v == null || !mounted) return;
    final cut = numOf(v['deduction']);
    if (cut > owes || cut > due) return snack(context, 'That is more than they owe or are due.'.tr);
    final api = AppScope.of(context).session.api;
    Map? paid;
    if (await guard(context, () async => paid = await api.postJson('/payroll/pay', {
          'user_id': p['user_id'],
          'through': v['through'],
          'deduction': cut,
          'method': v['method'],
          'reference': v['reference'],
        }) as Map)) {
      if (mounted) snack(context, '{0} was paid {1}'.trf([_name(p), rupees(paid?['net_paid'])]));
      setState(() => _gen++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manage = AppScope.of(context).session.can('payroll:payment:create');
    return Screen(
      title: manage ? 'Wages'.tr : 'My pay'.tr,
      body: manage ? _everyone() : _mine(),
    );
  }

  Widget _everyone() => Loader<(List, List)>(
        key: ValueKey(_gen),
        load: (api) async => (await api.getJson('/payroll/summary') as List, await api.getJson('/payroll/payments') as List),
        builder: (c, d, reload) {
          final (owed, pays) = d;
          _people = owed;
          final names = {for (final p in owed) '${p['user_id']}': _name(p)};
          return ListView(padding: const EdgeInsets.all(16), children: [
            hint('Daily wages come from attendance. Add piece work, overtime or a bonus here, then Pay to settle everything up to a date. Paying is what counts wages in your profit.'.tr),
            gap(12),
            metricGrid([
              Metric('Owed to staff now'.tr, rupees(owed.fold<num>(0, (a, p) => a + numOf(p['owed_gross']))), color: brandGold),
              Metric('Advances out'.tr, rupees(owed.fold<num>(0, (a, p) => a + numOf(p['advance_balance'])))),
            ]),
            gap(12),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => _work(null), child: Text('Work or bonus'.tr))),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton(onPressed: () => _advance(null), child: Text('Advance'.tr))),
            ]),
            gap(12),
            for (final p in owed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: _name(p),
                  lines: [
                    '${roleWords['${p['role']}'] ?? p['role'] ?? ''}',
                    'Daily {0} · Piece/OT/bonus {1}'.trf([rupees(p['pending_daily']), rupees(p['pending_extras'])]),
                    'Advance owed {0}'.trf([rupees(p['advance_balance'])]),
                  ],
                  trailing: Text(rupees(p['owed_gross']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => actionSheet(context, _name(p), [
                    if (numOf(p['owed_gross']) > 0) ('Pay'.tr, () => _pay(p)),
                    ('Add work or bonus'.tr, () => _work(p)),
                    ('Advance'.tr, () => _advance(p)),
                  ]),
                ),
              ),
            heading('Recent pay-outs'.tr),
            if (pays.isEmpty) hint('No pay-outs yet.'.tr),
            for (final p in pays.take(20))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: names['${p['user_id']}'] ?? '(former staff)'.tr,
                  lines: [
                    '${p['paid_on']} · ${methodWord(p['method'])}',
                    'Earned {0} · Taken back {1}'.trf([rupees(numOf(p['gross_daily']) + numOf(p['gross_extras'])), rupees(p['deductions'])]),
                  ],
                  trailing: Text(rupees(p['net_paid']), style: const TextStyle(fontWeight: FontWeight.w700, color: okGreen)),
                ),
              ),
          ]);
        },
      );

  Widget _mine() => Loader<Map>(
        load: (api) async => (await api.getJson('/payroll/me')) as Map,
        builder: (c, me, reload) => ListView(padding: const EdgeInsets.all(16), children: [
          hint('What you have earned and not been paid yet, any advance you owe, and your last pay-outs.'.tr),
          gap(12),
          metricGrid([
            Metric('Daily wages due'.tr, rupees(me['pending_daily']), color: okGreen),
            Metric('Piece work, overtime, bonus'.tr, rupees(me['pending_extras'])),
            Metric('Advance I owe'.tr, rupees(me['advance_balance']), color: brandGold),
            Metric('Total waiting for me'.tr, rupees(me['owed_gross'])),
          ]),
          heading('Work waiting to be paid'.tr),
          if ((me['pending_entries'] as List).isEmpty) hint('Nothing waiting.'.tr),
          for (final e in me['pending_entries'] as List)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: '${e['description']}',
                lines: ['${e['work_date']} · ${_kindWords[e['kind']] ?? e['kind']}'],
                trailing: Text(rupees(e['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          heading('My last pay-outs'.tr),
          for (final p in me['recent_payments'] as List)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: '${p['paid_on']}',
                lines: [
                  '{0} · Earned {1} · Taken back {2}'.trf([methodWord(p['method']), rupees(numOf(p['gross_daily']) + numOf(p['gross_extras'])), rupees(p['deductions'])]),
                ],
                trailing: Text(rupees(p['net_paid']), style: const TextStyle(fontWeight: FontWeight.w700, color: okGreen)),
              ),
            ),
        ]),
      );
}

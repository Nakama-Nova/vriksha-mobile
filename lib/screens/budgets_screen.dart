import 'package:flutter/material.dart';

import '../kit.dart';
import '../theme.dart';
import '../lang.dart';

Map<String, String> get _categoryWords => {'machines': 'Machines'.tr, 'raw_materials': 'Raw materials'.tr};
Map<String, String> get _stateWords => {'ok': 'On track'.tr, 'warning': 'Nearly used'.tr, 'over': 'Over budget'.tr, 'no_budget': 'No budget'.tr};
List<String> get _months => [
  'January'.tr, 'February'.tr, 'March'.tr, 'April'.tr, 'May'.tr, 'June'.tr, 'July'.tr, 'August'.tr, 'September'.tr, 'October'.tr, 'November'.tr, 'December'.tr,
];

String categoryWord(Object? c) => _categoryWords['$c'] ?? '$c';

Color stateColour(String state) => switch (state) {
      'over' => badRed,
      'warning' => brandGold,
      'ok' => okGreen,
      _ => textMuted,
    };

/// "March 2026", or "Year 2026–27" for a financial year (April to March).
String periodLabel(String period, Object? start) {
  final d = DateTime.tryParse('${start ?? ''}');
  if (d == null) return '';
  if (period == 'financial_year') return 'Year {0}–{1}'.trf([d.year, ((d.year + 1) % 100).toString().padLeft(2, '0')]);
  return '${_months[d.month - 1]} ${d.year}';
}

/// (percent used, state, words) for a budget of [amount] with [spent] used so far; the
/// same rule as the desktop: amber from 80%, red when all of it is used.
(double, String, String) usageText(double amount, double spent) {
  if (amount <= 0) return (0, 'no_budget', 'No budget set'.tr);
  final pct = spent / amount * 100;
  final state = spent >= amount ? 'over' : (pct >= 80 ? 'warning' : 'ok');
  final left = amount - spent;
  return (pct, state, '{0}% used · {1}'.trf([pct.toStringAsFixed(0), left >= 0 ? '{0} left'.trf([rupees(left)]) : '{0} over'.trf([rupees(-left)])]));
}

double _num(Object? v) => double.tryParse('${v ?? ''}') ?? 0;

/// Budgets for machines and raw materials: this month and this financial year. Buying is
/// never blocked. Owner and manager look; only the owner sets or removes a budget.
class BudgetsScreen extends StatefulWidget {
  const BudgetsScreen({super.key});
  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends State<BudgetsScreen> {
  int _gen = 0;

  Future<void> _set(Map s) async {
    final v = await showForm(
      context,
      'Budget: {0} · {1}'.trf([categoryWord(s['category']), periodLabel('${s['period']}', s['period_start'])]),
      [
        F('amount', 'Budget'.tr, kind: K.money, initial: s['amount'], hint: 'Spent so far {0}'.trf([rupees(s['spent'])])),
        F('notes', 'Note'.tr, initial: s['notes'], hint: 'optional'),
      ],
    );
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(
        context,
        () async => api.putJson('/budgets/', {
              'category': s['category'],
              'period': s['period'],
              'starts_on': s['period_start'],
              'amount': '${v['amount'] ?? 0}',
              'notes': v['notes'],
            }),
        done: 'Budget saved'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _remove(Map s) async {
    final ok = await confirm(
        context,
        'Remove budget'.tr,
        'Remove the {0} budget for {1}? What was spent is not touched.'.trf([categoryWord(s['category']).toLowerCase(), periodLabel('${s['period']}', s['period_start'])]),
        ok: 'Remove'.tr);
    if (!ok || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.deleteJson('/budgets/${s['id']}'), done: 'Budget removed'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _approveOverrun(Map s) async {
    final v = await showForm(
      context,
      'Approve budget overrun'.tr,
      [
        F('extra_amount', 'Extra amount (₹)'.tr, kind: K.money, initial: '5000', required: true),
      ],
      ok: 'Approve'.tr,
    );
    if (v == null || !mounted) return;
    final extra = _num(v['extra_amount']);
    if (extra <= 0) return;
    final api = AppScope.of(context).session.api;
    if (await guard(
      context,
      () async => api.postJson('/budgets/${s['id']}/approve-overrun?extra_amount=$extra', {}),
      done: 'Overrun approved'.tr,
    )) {
      setState(() => _gen++);
    }
  }

  Widget _card(Map s, bool owner) {
    final amount = _num(s['amount']);
    final spent = _num(s['spent']);
    final (pct, fallbackState, words) = usageText(amount, spent);
    final state = '${s['state'] ?? fallbackState}';
    final colour = stateColour(state);
    final shown = _num(s['percent_used'] ?? pct);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${categoryWord(s['category'])} · ${periodLabel('${s['period']}', s['period_start'])}',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          gap(6),
          Text('${rupees(spent)}${amount > 0 ? '  of  {0}'.trf([rupees(amount)]) : ''}',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          gap(8),
          LinearProgressIndicator(
            value: (shown.clamp(0, 100)) / 100,
            color: colour,
            backgroundColor: lineColor,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          gap(6),
          Text(words, style: TextStyle(color: colour, fontWeight: FontWeight.w600)),
          gap(4),
          Text(
            '{0}{1} today'.trf([s['category'] == 'machines' ? 'Machines are worth '.tr : 'Stock is worth '.tr, rupees(s['current_value'])]),
            style: const TextStyle(color: textMuted, fontSize: 13),
          ),
          if (owner)
            Wrap(spacing: 8, children: [
              TextButton(onPressed: () => _set(s), child: Text(amount > 0 ? 'Change budget'.tr : 'Set a budget'.tr)),
              if (state == 'over' && s['id'] != null)
                TextButton(onPressed: () => _approveOverrun(s), child: Text('Approve overrun…'.tr)),
            ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final owner = AppScope.of(context).session.can('budgets:budget:write');
    return Screen(
      title: 'Budgets'.tr,
      body: Loader<(List, List)>(
        key: ValueKey(_gen),
        load: (api) async => (await api.getJson('/budgets/current') as List, await api.getJson('/budgets/', {'limit': '200'}) as List),
        builder: (c, d, reload) {
          final (current, all) = d;
          final hot = [for (final s in current) if (s['state'] == 'warning' || s['state'] == 'over') s];
          return ListView(padding: const EdgeInsets.all(16), children: [
            hint('A budget is a guide: buying is never stopped when one is used up. The bar turns amber at 80% and red when it is all used.'
                '{0}'.trf([owner ? " Tap a card's button to set or change its budget.".tr : ''])),
            if (hot.isNotEmpty) ...[
              gap(12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (hot.any((s) => s['state'] == 'over') ? badRed : brandGold).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '⚠️  ${[
                    for (final s in hot)
                      '${categoryWord(s['category'])} (${periodLabel('${s['period']}', s['period_start']).toLowerCase()}): ${(_stateWords['${s['state']}'] ?? '').toLowerCase()}',
                  ].join('   ·   ')}',
                ),
              ),
            ],
            gap(12),
            for (final s in current) ...[_card(s, owner), gap(10)],
            gap(6),
            heading('Every budget set'.tr),
            if (all.isEmpty) hint('No budgets set yet.'.tr),
            for (final s in all)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${periodLabel('${s['period']}', s['period_start'])} · ${categoryWord(s['category'])}',
                  lines: [
                    'Budget {0} · spent {1}'
                        '{2}'.trf([s['amount'] == null ? '—' : rupees(s['amount']), rupees(s['spent']), s['remaining'] == null ? '' : ' · left {0}'.trf([rupees(s['remaining'])])]),
                  ],
                  trailing: Text(_stateWords['${s['state']}'] ?? '${s['state']}',
                      style: TextStyle(color: stateColour('${s['state']}'), fontWeight: FontWeight.w600, fontSize: 12)),
                  onTap: owner && s['id'] != null
                      ? () => actionSheet(context, '{0} budget'.trf([categoryWord(s['category'])]), [
                            ('Change budget'.tr, () => _set(s)),
                            ('Remove budget'.tr, () => _remove(s)),
                          ])
                      : null,
                ),
              ),
          ]);
        },
      ),
    );
  }
}

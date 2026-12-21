import 'package:flutter/material.dart';

import '../charts.dart';
import '../kit.dart';
import '../theme.dart';
import '../lang.dart';

/// Profit: sales billed minus timber bought, wages paid and expenses (owner and manager).
class ProfitScreen extends StatefulWidget {
  const ProfitScreen({super.key});
  @override
  State<ProfitScreen> createState() => _ProfitScreenState();
}

class _ProfitScreenState extends State<ProfitScreen> {
  String _period = 'month';

  @override
  Widget build(BuildContext context) {
    final (start, end) = periodRange(_period);
    return Screen(
      title: 'Profit'.tr,
      body: Loader<Map>(
        key: ValueKey(_period),
        load: (api) async => (await api.getJson('/reports/profit', {
          'start_date': ?start,
          'end_date': ?end,
        })) as Map,
        builder: (c, r, reload) {
          final loss = numOf(r['profit']) < 0;
          final tint = loss ? badRed : okGreen;
          return ListView(padding: const EdgeInsets.all(16), children: [
            PeriodPicker(value: _period, onChanged: (v) => setState(() => _period = v)),
            gap(12),
            metricGrid([
              Metric('Sales billed'.tr, rupees(r['sales']), color: okGreen),
              Metric('Timber & materials bought'.tr, rupees(r['purchases'])),
              Metric('Wages paid'.tr, rupees(r['wages'])),
              Metric('Other expenses'.tr, rupees(r['expenses'])),
              Metric('Profit'.tr, rupees(r['profit']), color: tint),
              Metric('Margin'.tr, '${numOf(r['margin_pct']).toStringAsFixed(1)}%', color: tint),
            ]),
            gap(12),
            kv('Owed to staff now'.tr, rupees(r['unpaid_wages'])),
            kv('Advances staff owe you'.tr, rupees(r['advances_outstanding'])),
            kv('Timber and materials in stock'.tr, rupees(r['raw_material_stock_value'])),
            // the profit above counts demolition work in full
            if (numOf(r['partners_share']) != 0)
              kv('Partners\' part of demolition {0} so far'.trf([numOf(r['partners_share']) > 0 ? 'profit' : 'loss']),
                  rupees(numOf(r['partners_share']).abs())),
            if ((r['expenses_by_category'] as List).isNotEmpty) ...[
              gap(),
              DonutChartCard(
                title: 'Expense breakdown'.tr,
                subtitle: 'Other expenses by category'.tr,
                slices: [
                  for (final x in r['expenses_by_category'] as List)
                    DonutSlice(
                      label: '${x['category']}',
                      value: numOf(x['total']).toDouble(),
                      displayValue: rupees(x['total']),
                    ),
                ],
              ),
              Text(
                'Expenses: {0}'.trf([[for (final x in r['expenses_by_category'] as List) '${x['category']} ${rupees(x['total'])}'].join('  ·  ')]),
                style: const TextStyle(fontSize: 12, color: textMuted),
              ),
            ],
            heading('Month by month'.tr),
            if ((r['months'] as List).isNotEmpty)
              TrendChartCard(
                title: 'Monthly trend'.tr,
                subtitle: 'Sales, total costs, and net profit'.tr,
                labels: [for (final m in r['months'] as List) '${m['month']}'],
                series: [
                  TrendSeries(
                    label: 'Sales'.tr,
                    values: [
                      for (final m in r['months'] as List)
                        numOf(m['sales']).toDouble() + numOf(m['other_income']).toDouble(),
                    ],
                    color: brandGold,
                  ),
                  TrendSeries(
                    label: 'Costs'.tr,
                    values: [
                      for (final m in r['months'] as List)
                        numOf(m['purchases']).toDouble() +
                            numOf(m['wages']).toDouble() +
                            numOf(m['expenses']).toDouble(),
                    ],
                    color: const Color(0xFFD97706),
                  ),
                  TrendSeries(
                    label: 'Profit'.tr,
                    values: [for (final m in r['months'] as List) numOf(m['profit']).toDouble()],
                    color: okGreen,
                  ),
                ],
              ),
            for (final m in r['months'] as List)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(children: [
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Text('${m['month']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(rupees(m['profit']),
                            style: TextStyle(fontWeight: FontWeight.w700, color: numOf(m['profit']) < 0 ? badRed : okGreen)),
                      ]),
                      kv('Sales'.tr, rupees(m['sales'])),
                      kv('Materials'.tr, rupees(m['purchases'])),
                      kv('Wages'.tr, rupees(m['wages'])),
                      kv('Expenses'.tr, rupees(m['expenses'])),
                    ]),
                  ),
                ),
              ),
            gap(),
            hint('Profit here is what came in minus what went out in the same dates. Timber counts when you buy it, so a big purchase lowers that month; the stock still on the shelf is shown above and is not lost.'.tr),
          ]);
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../lang.dart';

/// Reports, the rest of them: GST summary, this period against the one before, what each
/// product earns, who the best and quiet buyers are, how long stock lasts, and the three
/// business lines (shop, timber depot, demolition). The same figures as the desktop.
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});
  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

String _pct(Object? v) => v == null ? '-' : '${numOf(v) >= 0 ? '+' : ''}${numOf(v).toStringAsFixed(1)}%';

class _InsightsScreenState extends State<InsightsScreen> {
  String _period = 'month';

  @override
  Widget build(BuildContext context) {
    final (start, end) = periodRange(_period);
    final q = {'start_date': ?start, 'end_date': ?end};
    return Screen(
      title: 'Sales insights'.tr,
      body: Loader<List>(
        key: ValueKey(_period),
        load: (api) => Future.wait([
          api.getJson('/reports/gst-summary', q),
          api.getJson('/reports/compare', q),
          api.getJson('/reports/product-earnings', {...q, 'limit': '10'}),
          api.getJson('/reports/customers', {...q, 'limit': '10'}),
          api.getJson('/reports/stock-cover', {'limit': '10'}),
          api.getJson('/reports/business-lines', q),
        ]),
        builder: (c, d, reload) {
          final gst = (d[0] ?? {}) as Map, cmp = (d[1] ?? {}) as Map;
          final earn = (d[2] as List?) ?? const [], cust = (d[3] ?? {}) as Map;
          final cover = (d[4] as List?) ?? const [], lines = (d[5] ?? {}) as Map;
          final cur = (cmp['current'] ?? {}) as Map, prev = (cmp['previous'] ?? {}) as Map, chg = (cmp['change_pct'] ?? {}) as Map;
          return ListView(padding: const EdgeInsets.all(16), children: [
            PeriodPicker(value: _period, onChanged: (v) => setState(() => _period = v)),
            heading('GST summary'.tr),
            WarmCard(
                child: Column(children: [
              kv('Taxable value'.tr, rupees(gst['taxable_value'])),
              kv('CGST', rupees(gst['cgst_total'])),
              kv('SGST', rupees(gst['sgst_total'])),
              kv('IGST', rupees(gst['igst_total'])),
              kv('Total tax'.tr, rupees(gst['total_tax'])),
            ])),
            heading('Against the days before'.tr),
            hint('{0} to {1}, against {2} to {3}'.trf([
              showDate(cmp['start_date']), showDate(cmp['end_date']), showDate(cmp['previous_start']), showDate(cmp['previous_end'])
            ])),
            gap(6),
            for (final r in [
              ('Sales'.tr, rupees(cur['revenue']), rupees(prev['revenue']), chg['revenue']),
              ('Bills'.tr, '${numOf(cur['orders']).toInt()}', '${numOf(prev['orders']).toInt()}', chg['orders']),
              ('Average bill'.tr, rupees(cur['average_bill']), rupees(prev['average_bill']), chg['average_bill']),
              ('Discount given'.tr, rupees(cur['discount']), rupees(prev['discount']), chg['discount']),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(title: r.$1, lines: ['${r.$2}  ·  ${'before'.tr} ${r.$3}'], trailing: Text(_pct(r.$4), style: const TextStyle(fontWeight: FontWeight.w600))),
              ),
            heading('What each product earns'.tr),
            if (earn.isEmpty) hint('No sales in this period.'.tr),
            for (final p in earn.cast<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${p['name']}',
                  lines: [
                    '${p['sku'] ?? ''} · ${'{0} sold'.trf([numOf(p['quantity_sold']).toInt()])}',
                    p['earned'] == null
                        ? 'Sales {0}, no cost entered'.trf([rupees(p['revenue'])])
                        : 'Sales {0}, cost {1}'.trf([rupees(p['revenue']), rupees(p['cost'])]),
                  ],
                  trailing: Text(p['earned'] == null ? '-' : '${rupees(p['earned'])}\n${numOf(p['margin_pct']).toStringAsFixed(0)}%',
                      textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            heading('Best buyers'.tr),
            for (final p in ((cust['top'] as List?) ?? const []).cast<Map>())
              Padding(padding: const EdgeInsets.only(bottom: 8), child: _buyer(p)),
            if (((cust['top'] as List?) ?? const []).isEmpty) hint('No bills in this period.'.tr),
            if ((cust['walk_in'] as Map?) != null && numOf((cust['walk_in'] as Map)['bills']) > 0)
              kv('Walk-in buyers'.tr, '${'{0} bills'.trf([numOf(cust['walk_in']['bills']).toInt()])} · ${rupees(cust['walk_in']['spent'])}'),
            heading('Buyers who have not been back'.tr),
            hint('Not seen for {0} days or more.'.trf([numOf(cust['quiet_days']).toInt()])),
            for (final p in ((cust['quiet'] as List?) ?? const []).cast<Map>())
              Padding(padding: const EdgeInsets.only(bottom: 8), child: _buyer(p)),
            heading('How long stock will last'.tr),
            if (cover.isEmpty) hint('Nothing to show yet.'.tr),
            for (final s in cover.cast<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${s['name']}',
                  lines: ['${s['sku'] ?? ''} · ${'{0} in stock, selling {1} a day'.trf([numOf(s['free_stock']).toInt(), numOf(s['per_day']).toStringAsFixed(1)])}'],
                  trailing: StatusChip('{0} days'.trf([numOf(s['days_left']).toInt()]), numOf(s['days_left']) <= 14 ? badRed : okGreen),
                ),
              ),
            heading('Shop, timber depot and demolition'.tr),
            for (final l in ((lines['lines'] as List?) ?? const []).cast<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${l['name']}',
                  lines: ['Money in {0} · money out {1}'.trf([rupees(l['income_total']), rupees(l['cost_total'])])],
                  trailing: Text(rupees(l['result']),
                      style: TextStyle(fontWeight: FontWeight.w700, color: numOf(l['result']) < 0 ? badRed : okGreen)),
                  onTap: () => infoSheet(context, '${l['name']}', [
                    heading('Money in'.tr),
                    for (final e in ((l['income'] as Map?) ?? const {}).entries) kv('${e.key}', rupees(e.value)),
                    heading('Money out'.tr),
                    for (final e in ((l['costs'] as Map?) ?? const {}).entries) kv('${e.key}', rupees(e.value)),
                  ]),
                ),
              ),
            if (lines['result'] != null) kv('All together'.tr, rupees(lines['result']), color: numOf(lines['result']) < 0 ? badRed : okGreen),
          ]);
        },
      ),
    );
  }

  Widget _buyer(Map p) => RowCard(
        title: '${p['name']}',
        lines: [
          '${'{0} bills'.trf([numOf(p['bills']).toInt()])} · ${'last {0}'.trf([showDate(p['last_bill_on'])])}',
          if ('${p['phone'] ?? ''}'.isNotEmpty) '${p['phone']}',
        ],
        trailing: Text(rupees(p['spent']), style: const TextStyle(fontWeight: FontWeight.w600)),
      );
}

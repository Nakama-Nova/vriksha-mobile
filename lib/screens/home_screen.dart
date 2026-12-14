import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../lang.dart';

/// (month name, rupees) for the last six months, oldest first. [what] is `sales`,
/// `spending` (materials, wages and expenses) or `profit`. [rows] are the months of
/// GET /reports/profit, which leaves out months where nothing happened.
List<(String, double)> monthBars(List rows, String what, [DateTime? now]) {
  final today = now ?? DateTime.now();
  final byMonth = {for (final m in rows.cast<Map>()) '${m['month']}': m};
  return [
    for (var back = 5; back >= 0; back--) _bar(byMonth, DateTime(today.year, today.month - back), what),
  ];
}

(String, double) _bar(Map<String, Map> byMonth, DateTime month, String what) {
  final m = byMonth[isoDate(month).substring(0, 7)] ?? const {};
  double n(String key) => numOf(m[key]).toDouble();
  final value = what == 'spending' ? n('purchases') + n('wages') + n('expenses') : n(what);
  return (niceDate(month).substring(3, 6), value);
}

/// Greeting, today's numbers and a six-month chart (for those who may see them), and
/// quick actions.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Good morning'.tr : (hour < 17 ? 'Good afternoon'.tr : 'Good evening'.tr);
    final sub = switch (s.role) {
      'achari' => 'Manage manufacturing and stock'.tr,
      'worker' => 'Your daily attendance and basic stock'.tr,
      _ => "Here's your business at a glance".tr,
    };

    return Screen(
      title: greeting,
      subtitle: sub,
      flat: true,
      body: s.can('reports:dashboard:read')
          ? Loader<(Map, List?)>(
              load: (api) async {
                final today = (await api.getJson('/dashboard/summary')) as Map;
                return (today, s.can('reports:report:read') ? await _months(api) : null);
              },
              builder: (c, data, reload) => _page(c, data.$1, data.$2),
            )
          : _page(context, null, null),
    );
  }

  /// The chart is extra: Home still opens if it cannot be fetched.
  Future<List?> _months(ApiClient api) async {
    final now = DateTime.now();
    try {
      final r = (await api.getJson('/reports/profit', {
        'start_date': isoDate(DateTime(now.year, now.month - 5)),
        'end_date': isoDate(now),
      })) as Map;
      return r['months'] as List?;
    } on ApiException {
      return null;
    }
  }

  Widget _page(BuildContext context, Map? d, List? months) {
    final top = (d?['top_products'] as List? ?? const []).cast<Map>();
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      _Hero(
        label: d == null ? 'Today'.tr : "Today's revenue".tr,
        figure: d == null ? niceDate(DateTime.now()) : rupees(d['today_revenue']),
        note: d == null ? null : "Today's sales: {0}".trf([numOf(d['today_sales_count']).toInt()]),
      ),
      if (d != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            gap(16),
            metricGrid([
              Metric('Low stock'.tr, '${numOf(d['low_stock_count']).toInt()}', color: badRed),
              Metric('Wages due'.tr, rupees(d['pending_wages_total']), color: brandGold),
            ]),
            if (months != null) ...[heading('Last six months'.tr), MonthChart(months)],
            if (top.isNotEmpty) heading('Top products'.tr),
            for (final p in top)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${p['name']}',
                  lines: ['${numOf(p['quantity_sold']).toInt()} sold'],
                  trailing: Text(rupees(p['revenue']), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
          ]),
        ),
    ]);
  }
}

/// The header carried down the page: one big figure, with the quick actions sitting
/// half over its lower edge.
class _Hero extends StatelessWidget {
  const _Hero({required this.label, required this.figure, this.note});
  final String label;
  final String figure;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.session;
    final actions = [
      if (s.can('sales:sale:create')) (Icons.receipt_long, 'New bill'.tr, 'bill'),
      if (s.allows('stock')) (Icons.inventory_2_outlined, 'View stock'.tr, 'stock'),
      if (s.can('sales:customer:write')) (Icons.person_add_alt, 'Add buyer'.tr, 'buyers'),
    ];
    return Stack(children: [
      Padding(
        padding: EdgeInsets.only(bottom: actions.isEmpty ? 0 : 26),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(20, 6, 20, actions.isEmpty ? 22 : 42),
          decoration: const BoxDecoration(
            gradient: heroGradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 13, color: lineColor)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(figure, style: serif(38, color: surfaceWarm))),
            if (note != null) Text(note!, style: const TextStyle(fontSize: 12, color: lineColor)),
          ]),
        ),
      ),
      if (actions.isNotEmpty)
        Positioned(
          left: 16,
          right: 16,
          bottom: 0,
          height: 52,
          // stretch, or each button is only as tall as its words
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, a) in actions.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: Colors.white,
                  elevation: 4,
                  shadowColor: const Color(0x4D5A2A06),
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => scope.go(a.$3),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(children: [
                          Icon(a.$1, size: 18, color: brandGold),
                          const SizedBox(width: 6),
                          Text(a.$2, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textBrown)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ]),
        ),
    ]);
  }
}

/// Sales, spending or profit as one bar a month; tap a bar to read its figure.
class MonthChart extends StatefulWidget {
  const MonthChart(this.months, {super.key, this.now});
  final List months;
  final DateTime? now; // tests pass their own

  @override
  State<MonthChart> createState() => _MonthChartState();
}

class _MonthChartState extends State<MonthChart> {
  String _what = 'sales';
  int _picked = 5; // this month

  @override
  Widget build(BuildContext context) {
    final bars = monthBars(widget.months, _what, widget.now);
    final top = bars.fold<double>(0, (a, b) => math.max(a, b.$2.abs()));
    final (month, value) = bars[_picked];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'sales', label: Text('Sales'.tr)),
              ButtonSegment(value: 'spending', label: Text('Spending'.tr)),
              ButtonSegment(value: 'profit', label: Text('Profit'.tr)),
            ],
            selected: {_what},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _what = v.first),
          ),
          gap(14),
          hint(month),
          Text(rupees(value), style: serif(28, color: value < 0 ? badRed : textBrown)),
          gap(12),
          SizedBox(
            height: 130,
            child: Row(children: [
              for (final (i, b) in bars.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == _picked,
                    label: '${b.$1} ${rupees(b.$2)}',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _picked = i),
                      child: Column(children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: top == 0 ? 0.02 : math.max(b.$2.abs() / top, 0.02),
                              child: Container(
                                width: 18,
                                decoration: BoxDecoration(
                                  color: (b.$2 < 0 ? badRed : brandGold).withValues(alpha: i == _picked ? 1 : 0.4),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                            ),
                          ),
                        ),
                        gap(6),
                        ExcludeSemantics(child: hint(b.$1)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

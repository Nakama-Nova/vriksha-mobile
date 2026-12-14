import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../kit.dart';
import '../theme.dart';
import 'bill_page.dart';
import '../lang.dart';

Map<String, String> get _payWords => {'paid': 'Paid'.tr, 'partial': 'Part paid'.tr, 'pending': 'Not paid yet'.tr};

/// A deleted bill stays in the history, marked cancelled (the desktop's is_cancelled).
bool isCancelled(Map sale) => '${sale['order_status'] ?? ''}' == 'cancelled';

/// The word and colour the desktop shows beside a bill.
String payWord(Map sale) {
  if (isCancelled(sale)) return 'Cancelled'.tr;
  final s = '${sale['payment_status'] ?? 'pending'}';
  return _payWords[s] ?? s;
}

Color payColour(Map sale) {
  if (isCancelled(sale)) return badRed;
  return switch ('${sale['payment_status']}') { 'paid' => okGreen, 'partial' => brandGold, _ => textMuted };
}

/// What a return will refund, as the server works it out (the desktop's refund_estimate): each
/// line's share of its total after its share of the bill's discount. [lines] holds every line
/// of the bill as (line total, quantity sold, quantity coming back). The credit note has the
/// real figure.
double refundEstimate(List<(Object?, int, int)> lines, Object? discount) {
  final gross = lines.fold<double>(0, (a, l) => a + numOf(l.$1).toDouble());
  final keep = gross > 0 ? 1 - math.min(numOf(discount).toDouble(), gross) / gross : 1.0;
  var sum = 0.0;
  for (final (total, sold, back) in lines) {
    if (sold > 0 && back > 0) sum += (numOf(total).toDouble() * back / sold * keep * 100).round() / 100;
  }
  return (sum * 100).round() / 100;
}

/// Bill History: past bills, optionally for one day; tap a bill to see it, take payments,
/// take goods back or delete it, as on the desktop.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  DateTime? _day;
  int _gen = 0;

  Future<void> _pick() async {
    final d = await showDatePicker(
        context: context,
        initialDate: _day ?? DateTime.now(),
        firstDate: DateTime(2020),
        lastDate: DateTime.now());
    if (d != null) setState(() => _day = d);
  }

  Future<void> _open(Map sale) async {
    await pushScoped<void>(context, BillPage(sale: sale));
    if (mounted) setState(() => _gen++); // payments, returns or a delete change the list
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Bill history'.tr,
        body: Loader<List>(
          key: ValueKey('$_gen$_day'),
          load: (api) async => (await api.getJson('/sales', {'limit': '100', 'date': ?(_day == null ? null : isoDate(_day!))})) as List,
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pick,
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(_day == null ? 'Filter by date'.tr : niceDate(_day!)),
                ),
              ),
              if (_day != null) TextButton(onPressed: () => setState(() => _day = null), child: Text('Clear'.tr)),
            ]),
            gap(12),
            if (rows.isEmpty) hint('No bills found.'.tr),
            for (final r in rows.cast<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${r['invoice_number'] ?? 'N/A'}',
                  lines: [showDate(r['created_at'])],
                  onTap: () => _open(r),
                  trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(rupees(r['total_amount']),
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            decoration: isCancelled(r) ? TextDecoration.lineThrough : null)),
                    Text(payWord(r), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: payColour(r))),
                  ]),
                ),
              ),
          ]),
        ),
      );
}

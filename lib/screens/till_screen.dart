import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'places_screen.dart' show placeName;
import '../lang.dart';

const _open = 'pos:till:open';
const _cashMove = 'pos:till:cash_move';
const _manage = 'pos:till:manage';

/// Bumped when a till or its takings change, so the Till screen and New Bill's line look again.
final tillChanged = ValueNotifier(0);

/// Notes and coins a drawer holds, largest first.
const denominations = ['500', '200', '100', '50', '20', '10', '5', '2', '1'];

/// What a count by denomination adds up to ({"500": 3} -> 1500).
int countTotal(Map<String, int> counts) => counts.entries.fold(0, (a, e) => a + int.parse(e.key) * e.value);

/// Tidies the close form: what was counted (a typed total wins over the count), and the notes
/// by value only if they add up to it, because the server refuses a count that does not.
String? tidyClose(Map<String, Object?> v) {
  final counts = <String, int>{};
  for (final d in denominations) {
    final n = v[d];
    if (n == null) continue;
    if (n is! int || n < 0) return '₹ {0}: a whole number of notes or coins.'.trf([d]);
    if (n > 0) counts[d] = n;
  }
  final typed = v['total'] as double?;
  if (typed == null && denominations.every((d) => v[d] == null)) return 'Count the drawer, or type the total.'.tr;
  if (typed != null && typed < 0) return 'The total cannot be negative.'.tr;
  final sum = countTotal(counts);
  final total = typed ?? sum.toDouble();
  v['counted_cash'] = total.toStringAsFixed(2);
  v['count_breakdown'] = counts.isNotEmpty && (total * 100).round() == sum * 100 ? counts : null;
  return null;
}

String closePreview(Map<String, Object?> v) {
  final sum = countTotal({for (final d in denominations) if (v[d] case final int n) d: n});
  return 'Counted total {0}'.trf([rupees(v['total'] ?? sum)]);
}

/// What is wrong with a cash in or out, or null.
String? cashProblem(Map<String, Object?> v) =>
    numOf(v['amount']) < 0.01 || '${v['reason'] ?? ''}'.trim().length < 3
        ? 'Give an amount and a reason (at least 3 letters).'.tr
        : null;

/// Why a till call did not go through, in words for the person at the counter.
String tillReason(ApiException e) => switch (e.status) {
      403 => 'You are not allowed to do this at this place.'.tr,
      0 => 'No connection to the server. Tills need the server; try again when it is back.'.tr,
      _ => e.message,
    };

/// A server time as local "05 Mar 2026, 14:05".
String whenText(Object? iso) =>
    DateTime.tryParse('${iso ?? ''}') == null ? '${iso ?? ''}' : '${showDate(iso)}, ${showTime(iso)}';

String _word(Object? s) {
  final t = '$s';
  return t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';
}

/// (kind, left, right). Kinds: title, text, rule, head, row, bold, blank.
typedef ReportLine = (String, String, String);

/// The X-report (till open) or Z-report (closed), the desktop's ui/till_render.py.
/// [showExpected] off leaves out what the drawer should hold: a cashier counts blind.
List<ReportLine> reportLines(Map shift, String place, {String? me, bool showExpected = true}) {
  final r = shift['report'] as Map? ?? const {};
  final closed = shift['status'] == 'closed';
  String by(Object? id) => me != null && id == me ? ' by you' : '';
  ReportLine row(String left, Object? value) => ('row', left, rupees(value));
  const ReportLine rule = ('rule', '', ''), blank = ('blank', '', '');
  final methods = (r['by_method'] as List? ?? const []).cast<Map>();
  final diff = numOf(shift['variance']);
  return [
    ('title', closed ? 'Z-REPORT' : 'X-REPORT (till open)', ''),
    ('text', place, ''),
    ('text', 'Opened ${whenText(shift['opened_at'])}${by(shift['opened_by'])}', ''),
    if (closed) ('text', 'Closed ${whenText(shift['closed_at'])}${by(shift['closed_by'])}', ''),
    rule,
    ('row', 'Bills', '${r['sales_count'] ?? 0}'),
    row('Sales total', r['sales_total']),
    row('Discount given', r['discount_total']),
    row('GST in sales', r['tax_total']),
    rule,
    ('head', 'Takings by method', ''),
    for (final m in methods) row('${_word(m['method'])} (${m['count'] ?? 0})', m['net']),
    if (methods.isEmpty) ('text', 'No payments yet', ''),
    rule,
    ('head', 'Cash drawer', ''),
    row('Opening float', r['opening_float']),
    row('+ Cash received', r['cash_received']),
    row('- Cash refunded', r['cash_refunded']),
    row('+ Cash put in', r['pay_in']),
    row('- Cash taken out', r['pay_out']),
    if (showExpected || closed) ('bold', 'Should hold', rupees(closed ? shift['expected_cash'] : r['expected_cash'])),
    if (closed) ...[
      ('bold', 'Counted', rupees(shift['counted_cash'])),
      ('bold', 'Difference', '${diff > 0 ? '+' : ''}${rupees(diff)}'),
      if ('${shift['close_note'] ?? ''}'.isNotEmpty) ('text', 'Note: ${shift['close_note']}', ''),
    ],
    if (numOf(r['cancelled_with_payments']) > 0)
      (
        'text',
        'Cancelled bills had ${rupees(r['cancelled_with_payments'])} taken. '
            'If it was handed back, record it as cash taken out.',
        ''
      ),
    for (final m in (shift['movements'] as List? ?? const []).cast<Map>())
      row('${m['kind'] == 'pay_in' ? '+' : '-'} ${m['reason']}', m['amount']),
    blank,
    blank,
    ('text', 'Cashier ____________', ''),
    blank,
    ('text', 'Manager ____________', ''),
  ];
}

/// The report as an 80 mm slip, in the app's own font (it has the ₹ sign), under the studio's logo.
Future<Uint8List> reportPdf(List<ReportLine> lines, ByteData fontData, [ByteData? logo]) {
  final font = pw.Font.ttf(fontData);
  final small = pw.TextStyle(font: font, fontSize: 9);
  final big = pw.TextStyle(font: font, fontSize: 11);
  pw.Widget line(ReportLine l) => switch (l.$1) {
        'rule' => pw.Divider(thickness: 0.5),
        'blank' => pw.SizedBox(height: 10),
        'title' => pw.Center(child: pw.Text(l.$2, style: big)),
        'row' || 'bold' => pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(child: pw.Text(l.$2, style: l.$1 == 'bold' ? big : small)),
            pw.SizedBox(width: 6),
            pw.Text(l.$3, style: l.$1 == 'bold' ? big : small),
          ]),
        _ => pw.Text(l.$2, style: l.$1 == 'head' ? big : small),
      };
  final doc = pw.Document(title: 'Till report')
    ..addPage(pw.Page(
      pageFormat: PdfPageFormat.roll80,
      build: (_) => pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // 12 mm tall, the same as on a bill
            if (logo != null)
              pw.Center(
                  child: pw.Image(pw.MemoryImage(logo.buffer.asUint8List(logo.offsetInBytes, logo.lengthInBytes)),
                      height: 12 * PdfPageFormat.mm)),
            for (final l in lines) line(l),
          ]),
    ));
  return doc.save();
}

Future<void> _share(BuildContext c, List<ReportLine> lines) async {
  try {
    final bytes = await reportPdf(
        lines, await rootBundle.load('assets/fonts/Inter.ttf'), await rootBundle.load('assets/brand/logo.png'));
    await Printing.sharePdf(bytes: bytes, filename: 'till-${isoDate(DateTime.now())}.pdf');
  } catch (_) {
    if (c.mounted) snack(c, 'Could not make the PDF. Try again.'.tr);
  }
}

// On screen the fixed headings are translated; lines with names and dates stay as the printed slip has them.
Widget _reportLine(ReportLine l) => switch (l.$1) {
      'title' => const SizedBox.shrink(), // the sheet has its own title
      'rule' => const Divider(),
      'blank' => gap(),
      'row' => kv(l.$2.tr, l.$3),
      'bold' => kv(l.$2.tr, l.$3, color: brandBrown),
      'head' => Text(l.$2.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
      _ => Text(l.$2.tr),
    };

/// The till the next bill falls into, if it is one this person may open.
Map? tillTarget(List<Map> sellers, String? chosen, bool Function(Object? place) mayOpen) {
  for (final p in sellers) {
    if ('${p['id']}' == chosen) return p['has_till'] == true && mayOpen(p['id']) ? p : null;
  }
  return null;
}

String tillHintText(Map place) => 'No till is open at {0}. '
    '{1}'.trf([place['name'], place['require_till'] == true ? 'Bills here are refused until you open it on the Till page.'.tr : "Open it on the Till page so today's cash adds up.".tr]);

/// New Bill's line when the place being sold from has a till and none is open. Tap to open it.
class TillHint extends StatelessWidget {
  const TillHint(this.place, {super.key});
  final Map place;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: tillChanged,
        builder: (_, n, _) => _TillHintLine(place, key: ValueKey('${place['id']}/$n')),
      );
}

class _TillHintLine extends StatefulWidget {
  const _TillHintLine(this.place, {super.key});
  final Map place;
  @override
  State<_TillHintLine> createState() => _TillHintLineState();
}

class _TillHintLineState extends State<_TillHintLine> {
  Future<Object?>? _current;

  @override
  Widget build(BuildContext context) => FutureBuilder<Object?>(
        future: _current ??= AppScope.of(context)
            .session
            .api
            .getJson('/pos/sessions/current', {'plant_unit_id': '${widget.place['id']}'}),
        builder: (context, snap) {
          // not known (still asking, or no answer) says nothing
          if (snap.connectionState != ConnectionState.done || snap.hasError || snap.data != null) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: RowCard(
              title: tillHintText(widget.place),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => pushScoped(context, TillScreen(place: '${widget.place['id']}')),
            ),
          );
        },
      );
}

class _Data {
  _Data(this.all, this.tills, this.place, this.shift, this.history);
  final List<Map> all, tills, history; // every place (for names), and those with a till for me
  final String? place;
  final Map? shift; // the open one at [place]
}

/// The counter's till: open a shift with the float counted, take cash in and out, see the
/// X-report, close by counting the drawer and get the Z-report. The desktop's Till screen.
class TillScreen extends StatefulWidget {
  const TillScreen({super.key, this.place});
  final String? place;
  @override
  State<TillScreen> createState() => _TillScreenState();
}

class _TillScreenState extends State<TillScreen> {
  late String? _place = widget.place;
  bool _busy = false;
  // what was typed into the close form, kept so a refused close (a note is needed) is not recounted
  final _count = <String, Object?>{};
  Object? _countFor;

  Future<_Data> _load(ApiClient api) async {
    final s = AppScope.of(context).session;
    final all = ((await api.getJson('/plant-units/')) as List).cast<Map>();
    final tills = [
      for (final p in all)
        if (p['has_till'] == true && p['is_active'] != false && s.can(_open, p['id'])) p
    ];
    final ids = [for (final p in tills) '${p['id']}'];
    final place = ids.contains(_place) ? _place : ids.firstOrNull;
    final shift = place == null ? null : await api.getJson('/pos/sessions/current', {'plant_unit_id': place}) as Map?;
    var history = <Map>[];
    if (s.can(_manage)) {
      try {
        history = ((await api.getJson('/pos/sessions', {'limit': '30'})) as List).cast<Map>();
      } on ApiException {
        // the till itself still works without the past shifts
      }
    }
    return _Data(all, tills, place, shift, history);
  }

  /// Run a till call and show the server's own reason if it fails. Either way look again:
  /// after a lost answer the screen shows whether it went through.
  Future<void> _run(Future<void> Function(ApiClient api) call, {required String done}) async {
    if (_busy) return;
    final api = AppScope.of(context).session.api;
    setState(() => _busy = true);
    try {
      await call(api);
      if (mounted) snack(context, done);
    } on ApiException catch (e) {
      if (e.status != 401 && mounted) snack(context, tillReason(e));
    } finally {
      tillChanged.value++;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openTill(String place) async {
    final v = await showForm(context, 'Open till'.tr, [F('float', 'Float counted into the drawer'.tr, kind: K.money)],
        ok: 'Open till'.tr, check: (v) => numOf(v['float']) < 0 ? 'The float cannot be negative.'.tr : null);
    if (v == null || !mounted) return;
    await _run(
        (api) => api.postJson('/pos/sessions', {'plant_unit_id': place, 'opening_float': numOf(v['float']).toStringAsFixed(2)}),
        done: 'Till opened'.tr);
  }

  Future<void> _cash(Map shift, String kind) async {
    final v = await showForm(
        context,
        kind == 'pay_in' ? 'Put cash in'.tr : 'Take cash out'.tr,
        [
          F('amount', 'Amount'.tr, kind: K.money),
          F('reason', 'Why'.tr, hint: 'e.g. float top-up, tea and sugar, bank drop'.tr),
        ],
        check: cashProblem);
    if (v == null || !mounted) return;
    await _run(
        (api) => api.postJson('/pos/sessions/${shift['id']}/cash',
            {'kind': kind, 'amount': numOf(v['amount']).toStringAsFixed(2), 'reason': v['reason']}),
        done: 'Saved'.tr);
  }

  Future<void> _close(Map shift, String name, bool manages) async {
    if (_countFor != shift['id']) _count.clear();
    _countFor = shift['id'];
    final expected = (shift['report'] as Map?)?['expected_cash'];
    final v = await showForm(
        context,
        'Close the till'.tr,
        [
          for (final d in denominations) F(d, '₹ {0}, how many'.trf([d]), kind: K.number, initial: _count[d]),
          F('total', 'Counted total'.tr, kind: K.money, initial: _count['total'], hint: 'Leave empty to use the count'.tr),
          F('note', 'Note'.tr, initial: _count['note'], hint: 'Needed only if the count differs'.tr),
        ],
        ok: 'Close the till'.tr,
        about: 'Count everything in the drawer, including the float you started with.'
            '{0}'.trf([manages ? ' The system expects {0}.'.trf([rupees(expected)]) : '']),
        check: tidyClose,
        preview: closePreview);
    if (v == null || !mounted) return;
    _count.addAll(v);
    Map? z;
    await _run((api) async {
      z = await api.postJson('/pos/sessions/${shift['id']}/close',
          {'counted_cash': v['counted_cash'], 'count_breakdown': v['count_breakdown'], 'note': v['note']}) as Map;
      _count.clear();
    }, done: 'Till closed'.tr);
    if (z != null && mounted) await _report(z!, name, showExpected: true);
  }

  Future<void> _report(Map shift, String place, {required bool showExpected}) {
    final lines = reportLines(shift, place, me: AppScope.of(context).session.userId, showExpected: showExpected);
    return infoSheet(context, shift['status'] == 'closed' ? 'Z-report'.tr : 'X-report'.tr, [
      for (final l in lines) _reportLine(l),
      gap(16),
      FilledButton.icon(
          onPressed: () => _share(context, lines),
          icon: const Icon(Icons.ios_share),
          label: Text('Share or print PDF'.tr)),
    ]);
  }

  List<Widget> _shut(_Data d) => [
        Text('No till is open at {0}. '
            'Count the cash in the drawer and open it before the first bill.'.trf([placeName(d.all, d.place)])),
        gap(12),
        FilledButton(onPressed: _busy ? null : () => _openTill(d.place!), child: Text('Open till'.tr)),
      ];

  List<Widget> _live(_Data d, Map shift) {
    final s = AppScope.of(context).session;
    final r = shift['report'] as Map? ?? const {};
    final at = shift['plant_unit_id'];
    final name = placeName(d.all, at);
    final me = s.userId;
    final mine = me != null && shift['opened_by'] == me;
    final manages = s.can(_manage, at);
    final methods = (r['by_method'] as List? ?? const []).cast<Map>();
    final moves = (shift['movements'] as List? ?? const []).cast<Map>();
    return [
      Text('{0}: open since {1} ({2}). '
          '{3} bill(s), {4} sold.'.trf([name, whenText(shift['opened_at']), mine ? 'you' : 'another cashier'.tr, r['sales_count'] ?? 0, rupees(r['sales_total'])])),
      heading('Takings by method'.tr),
      if (methods.isEmpty) hint('No payments yet'.tr),
      for (final m in methods) kv('${_word(m['method'])} (${m['count'] ?? 0})', rupees(m['net'])),
      heading('Cash drawer'.tr),
      kv('Opening float'.tr, rupees(r['opening_float'])),
      kv('+ Cash received'.tr, rupees(r['cash_received'])),
      kv('- Cash refunded'.tr, rupees(r['cash_refunded'])),
      kv('+ Cash put in'.tr, rupees(r['pay_in'])),
      kv('- Cash taken out'.tr, rupees(r['pay_out'])),
      if (manages) kv('Should hold'.tr, rupees(r['expected_cash']), color: brandBrown),
      if (moves.isNotEmpty) heading('Cash in and out'.tr),
      for (final m in moves) kv('${m['kind'] == 'pay_in' ? 'Put in'.tr : 'Taken out'.tr}: ${m['reason']}', rupees(m['amount'])),
      gap(16),
      Wrap(spacing: 10, runSpacing: 8, children: [
        if (s.can(_cashMove, at)) ...[
          OutlinedButton(onPressed: _busy ? null : () => _cash(shift, 'pay_in'), child: Text('Cash in'.tr)),
          OutlinedButton(onPressed: _busy ? null : () => _cash(shift, 'pay_out'), child: Text('Cash out'.tr)),
        ],
        OutlinedButton(onPressed: () => _report(shift, name, showExpected: manages), child: Text('X-report'.tr)),
        FilledButton(
            onPressed: _busy || !(mine || manages) ? null : () => _close(shift, name, manages),
            child: Text('Close till'.tr)),
      ]),
      if (!(mine || manages)) ...[gap(8), hint("Another cashier's till: a manager can close it".tr)],
    ];
  }

  List<Widget> _past(_Data d) => [
        heading('Past shifts'.tr),
        hint('Tap one for its report.'.tr),
        gap(8),
        for (final h in d.history)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: RowCard(
              title: '${placeName(d.all, h['plant_unit_id'])} · ${whenText(h['opened_at'])}',
              lines: [
                '{0} · Sales {1}'.trf([_word(h['status']), rupees((h['report'] as Map?)?['sales_total'])]),
                if (h['counted_cash'] != null) 'Counted {0} · Difference {1}'.trf([rupees(h['counted_cash']), rupees(h['variance'])]),
              ],
              onTap: () => _report(h, placeName(d.all, h['plant_unit_id']), showExpected: true),
            ),
          ),
      ];

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Till'.tr,
        body: ValueListenableBuilder(
          valueListenable: tillChanged,
          builder: (_, n, _) => Loader<_Data>(
            key: ValueKey('$_place/$n'),
            load: _load,
            builder: (context, d, _) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (d.tills.length > 1) ...[
                  DropdownButtonFormField<String>(
                    initialValue: d.place,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: 'Counter'.tr),
                    items: [for (final p in d.tills) DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}'))],
                    onChanged: _busy ? null : (v) => setState(() => _place = v),
                  ),
                  gap(14),
                ],
                if (d.place == null)
                  Text('There is no counter you may open a till at. '
                      'A place needs a till switched on (Places), and you need the right to open it.'.tr)
                else if (d.shift case final shift?)
                  ..._live(d, shift)
                else
                  ..._shut(d),
                if (AppScope.of(context).session.can(_manage)) ..._past(d),
              ],
            ),
          ),
        ),
      );
}

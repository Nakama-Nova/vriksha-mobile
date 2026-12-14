import 'dart:math';

import 'package:flutter/material.dart';

import '../kit.dart';
import '../theme.dart';
import 'demolition_screen.dart' show saleBases;
import 'places_screen.dart' show qtyText;
import '../lang.dart';

// The lines of a bill: products, timber from a lot, and things recovered from a demolished
// building. The server does the same sums when the bill is saved; this is what the counter
// shows first. The desktop's timber_bill, timber_line_dialog and recovered_line_dialog.

List<(String, Object?)> get _units => <(String, Object?)>[
  ('Cubic foot (cft)'.tr, 'cft'), ('Running foot (rft)'.tr, 'rft'), ('Piece'.tr, 'piece'), ('Kg (weigh it)'.tr, 'kg'), //
];
const _short = {'cft': 'cft', 'rft': 'rft', 'piece': 'pc', 'kg': 'kg'};
String get _badGst => 'Pick a GST rate or type one between 0 and 100.'.tr;

double _round(num v, int dp) => double.parse(v.toStringAsFixed(dp));

class BillLine {
  BillLine.product(this.id, this.name, this.price, this.gst)
      : server = null,
        ownBase = null,
        unit = null,
        tag = '';

  /// A line with its own money: timber, or something recovered. [server] is sent as it is.
  BillLine.own(
      {required this.id,
      required this.name,
      required this.price,
      required this.gst,
      required num base,
      required this.tag,
      required Map<String, Object?> this.server,
      this.unit})
      : ownBase = base;

  final String id;
  final String name;
  final num price;
  final num gst;
  final num? ownBase;
  final String? unit; // what a timber rate is per
  final String tag; // how much of it, for a line whose quantity is not stepped
  final Map<String, Object?>? server;
  int qty = 1; // products only

  /// Before GST.
  num get base => ownBase ?? price * qty;
  num get tax => base * gst / 100;
  Map<String, Object?> get request => server ?? {'item_id': id, 'quantity': qty};
}

/// (taxable amount, GST) for a line: rate x units, plus the charge, then GST on all of it.
(double, double) lineAmounts(num rate, num units, num charge, num gst) {
  final base = _round(rate * units, 2) + _round(charge, 2);
  return (base, _round(base * gst / 100, 2));
}

String _totalText(num rate, num units, num charge, Object? gst) {
  if (!_gstOk(gst)) return 'Enter a GST rate'.tr;
  final (base, tax) = lineAmounts(rate, units, charge, numOf(gst));
  return 'Line total {0}  ({1} + GST {2})'.trf([rupees(base + tax), rupees(base), rupees(tax)]);
}

bool _gstOk(Object? v) => v != null && numOf(v) >= 0 && numOf(v) <= 100;

bool _wholeIn(Object? v, num min, num max) => v != null && numOf(v) == numOf(v).truncate() && numOf(v) >= min && numOf(v) <= max;

// ---- timber ----------------------------------------------------------------

/// The units these pieces come to, or null when it has to be weighed (kg). For cubic and
/// running feet a kept offcut comes off; pieces and weight are for the cashier to settle.
double? billedAfterOffcut(Object? unit, int pieces, Map lot, Map? offcut) {
  final double qty;
  switch (unit) {
    case 'cft':
      qty = _round(numOf(lot['cft_per_piece']) * pieces, 3);
    case 'rft':
      qty = (numOf(lot['length_ft']) * pieces).toDouble();
    case 'piece':
      return pieces.toDouble();
    default:
      return null;
  }
  if (offcut == null) return qty;
  final n = numOf(offcut['pieces']), length = numOf(offcut['length_ft']);
  if (unit == 'rft') return max(qty - length * n, 0).toDouble();
  num size(String key) => numOf(offcut[key] ?? lot[key]);
  final quarter = size('girth_in') / 4;
  final section = lot['form'] == 'log' ? quarter * quarter : size('width_in') * size('thickness_in');
  return _round(max(qty - _round(section * length / 144 * n, 3), 0), 3);
}

/// What the server takes for the piece kept, or null. Measures left empty are the lot's own.
Map<String, Object?>? offcutOf(Map v, Map lot) {
  if (v['cut'] != true) return null;
  return {
    'length_ft': numOf(v['off_length']).toStringAsFixed(2),
    'pieces': v['off_pieces'] == null ? 1 : numOf(v['off_pieces']).toInt(),
    for (final k in lot['form'] == 'log' ? ['girth_in'] : ['width_in', 'thickness_in'])
      if (numOf(v[k]) > 0) k: numOf(v[k]).toStringAsFixed(2),
  };
}

/// The typed quantity, else the one worked out from the pieces.
double? _billed(Map v, Map lot) => v['timber_qty'] != null
    ? numOf(v['timber_qty']).toDouble()
    : billedAfterOffcut(v['unit'], numOf(v['pieces']).toInt(), lot, offcutOf(v, lot));

String? timberProblem(Map v, Map lot) {
  final have = numOf(lot['pieces']).toInt();
  if (!_wholeIn(v['pieces'], 1, have)) return 'Pieces: a whole number from 1 to {0}.'.trf([have]);
  if (v['cut'] == true) {
    if (numOf(v['off_length']) <= 0) return 'Enter the length of the piece.'.tr;
    if (v['off_pieces'] != null && !_wholeIn(v['off_pieces'], 1, 100000)) return 'Offcut pieces is a whole number.'.tr;
  }
  if ((_billed(v, lot) ?? 0) <= 0) return 'Enter the billed quantity (weigh it for kg).'.tr;
  if (numOf(v['rate']) <= 0) return 'Enter the rate.'.tr;
  return _gstOk(v['gst']) ? null : _badGst;
}

String timberPreview(Map v, Map lot) {
  final qty = _billed(v, lot);
  final units = qty == null ? 'weigh it and type the kg'.tr : '${qtyText(_round(qty, 3))} ${_short[v['unit']]}';
  return 'Billed: {0}\n{1}'.trf([units, _totalText(numOf(v['rate']), qty ?? 0, numOf(v['charge']), v['gst'])]);
}

/// The cart line for answers that passed [timberProblem].
BillLine timberLine(Map v, Map lot) {
  final pieces = numOf(v['pieces']).toInt(), unit = '${v['unit']}';
  final qty = _round(_billed(v, lot)!, 3);
  final rate = _round(numOf(v['rate']), 2), charge = _round(numOf(v['charge']), 2), gst = numOf(v['gst']);
  final note = '${v['charge_note'] ?? ''}';
  final offcut = offcutOf(v, lot);
  final units = '${qtyText(qty)} ${_short[unit]}';
  return BillLine.own(
    id: 'timber-${lot['id']}',
    name: '{0}: {1} pc, {2}{3}'
        '{4}'.trf([lot['label'], pieces, units, offcut == null ? '' : ' (cut to size)'.tr, charge > 0 ? ' + ${note.isEmpty ? 'charges' : note}' : '']),
    price: rate,
    unit: _short[unit],
    gst: gst,
    base: lineAmounts(rate, qty, charge, gst).$1,
    tag: '{0} pc · {1}'.trf([pieces, units]),
    server: {
      'timber_lot_id': lot['id'],
      'quantity': pieces,
      'unit': unit,
      'rate': rate.toStringAsFixed(2),
      'timber_qty': qty.toStringAsFixed(3),
      'gst_percent': gst.toStringAsFixed(2),
      if (charge > 0) 'charge': charge.toStringAsFixed(2),
      if (charge > 0 && note.isNotEmpty) 'charge_note': note,
      'offcut': ?offcut,
    },
  );
}

List<F> _timberFields(Map lot) => [
      F('pieces', 'Pieces (of {0})'.trf([lot['pieces']]), kind: K.number, initial: 1, required: true),
      F('unit', 'Sold by'.tr, kind: K.choice, choices: _units, initial: 'cft'),
      F('cut', 'Cut to size: keep the offcut in stock'.tr, kind: K.flag),
      F('off_length', 'Offcut: length, feet'.tr, kind: K.number),
      if (lot['form'] == 'log')
        F('girth_in', 'Offcut: girth, inches (empty: as the lot)'.tr, kind: K.number)
      else ...[
        F('width_in', 'Offcut: width, inches (empty: as the lot)'.tr, kind: K.number),
        F('thickness_in', 'Offcut: thickness, inches (empty: as the lot)'.tr, kind: K.number),
      ],
      F('off_pieces', 'Offcut: pieces (empty: 1)'.tr, kind: K.number),
      F('timber_qty', 'Billed quantity (empty: worked out)'.tr, kind: K.number),
      F('rate', 'Rate per unit'.tr, kind: K.money, required: true),
      F('charge', 'Extra charge'.tr, kind: K.money),
      F('charge_note', 'Charge for'.tr, hint: 'e.g. cutting, planing, carriage'.tr),
      // the usual rates for wood: 18 sawn timber and logs, 5 chips and wood waste, 0 firewood
      F('gst', 'GST % (18 timber, 5 waste, 0 firewood)'.tr, kind: K.number, initial: 18, required: true),
    ];

// ---- recovered items -------------------------------------------------------

String? recoveredProblem(Map v, Map item) {
  final have = numOf(item['quantity']);
  if (numOf(v['demo_qty']) <= 0) return 'Enter how much is sold.'.tr;
  if (numOf(v['demo_qty']) > have) return 'Only {0} {1} is left.'.trf([qtyText(have), item['unit']]);
  if (numOf(v['price']) <= 0) return 'Enter the price agreed.'.tr;
  if (!_gstOk(v['gst'])) return _badGst;
  if (v['basis'] == 'weight' && numOf(v['weight']) <= 0) return 'Sold by weight: enter the kg from the weighbridge slip.'.tr;
  return null;
}

/// The cart line for answers that passed [recoveredProblem].
BillLine recoveredLine(Map v, Map item) {
  final qty = _round(numOf(v['demo_qty']), 3), price = _round(numOf(v['price']), 2), gst = numOf(v['gst']);
  final byWeight = v['basis'] == 'weight';
  final weight = _round(numOf(v['weight']), 3);
  final slip = byWeight ? '${v['slip'] ?? ''}' : '';
  final much = '${qtyText(qty)} ${item['unit']}';
  return BillLine.own(
    id: 'demo-${item['id']}',
    name: '${item['label']}: $much${byWeight ? ', {0} kg'.trf([qtyText(weight)]) : ''}${slip.isEmpty ? '' : ' (slip {0})'.trf([slip])}',
    price: price,
    gst: gst,
    base: price,
    tag: much,
    server: {
      'demo_item_id': item['id'],
      'quantity': 1,
      'demo_qty': qty.toStringAsFixed(3),
      'rate': price.toStringAsFixed(2),
      'demo_gst': gst.toStringAsFixed(2),
      'sale_basis': ?v['basis'],
      if (byWeight) 'weight_kg': weight.toStringAsFixed(3),
      if (slip.isNotEmpty) 'weigh_slip': slip,
    },
  );
}

List<F> _recoveredFields(Map item) => [
      F('demo_qty', 'How much ({0})'.trf([item['unit']]), kind: K.number, initial: qtyText(item['quantity']), required: true),
      F('price', 'Price for it, before GST'.tr, kind: K.money, required: true),
      // none unless the accountant says so: 5 wood waste, 18 scrap and old wood
      F('gst', 'GST % (0 none, 5 waste, 18 scrap)'.tr, kind: K.number, initial: 0, required: true),
      F('basis', 'How sold'.tr, kind: K.choice, choices: saleBases),
      F('weight', 'By weight: kg'.tr, kind: K.number),
      F('slip', 'By weight: weighbridge slip no.'.tr),
    ];

// ---- picking ---------------------------------------------------------------

Future<Map?> _pick(BuildContext context, String title, List<Map> rows, String Function(Map) detail) => showModalBottomSheet<Map>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, controller) => ListView(controller: controller, padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
          Text(title, style: serif(24)),
          gap(8),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(title: '${r['label']}', lines: [detail(r)], onTap: () => Navigator.pop(sheet, r)),
            ),
        ]),
      ),
    );

/// Pick timber from the lots at [place] (null: the one shop) and say how it is sold.
Future<BillLine?> addTimber(BuildContext context, String? place) async {
  final api = AppScope.of(context).session.api;
  var lots = <Map>[];
  if (!await guard(context, () async {
        lots = ((await api.getJson('/sales/timber-lots', {'place_id': ?place})) as List).cast<Map>();
      }) ||
      !context.mounted) {
    return null;
  }
  if (lots.isEmpty) {
    snack(context, 'There is no timber in stock at this place. Receive a lot in Timber depot first.'.tr);
    return null;
  }
  final lot = await _pick(context, 'Add timber'.tr, lots, (l) => '{0} pc, {1} cft left'.trf([l['pieces'], numOf(l['cft']).toStringAsFixed(2)]));
  if (lot == null || !context.mounted) return null;
  final v = await showForm(context, '${lot['label']}', _timberFields(lot),
      ok: 'Add to bill'.tr, preview: (v) => timberPreview(v, lot), check: (v) => timberProblem(v, lot));
  return v == null ? null : timberLine(v, lot);
}

/// Pick something recovered from a demolished building, leaving out what is already on the bill.
Future<BillLine?> addRecovered(BuildContext context, Set<String> taken) async {
  final api = AppScope.of(context).session.api;
  var items = <Map>[];
  if (!await guard(context, () async {
        items = ((await api.getJson('/demolition/for-sale')) as List).cast<Map>();
      }) ||
      !context.mounted) {
    return null;
  }
  items = [for (final x in items) if (!taken.contains('demo-${x['id']}')) x];
  if (items.isEmpty) {
    snack(context, 'Nothing unsold is left to add. List what came out under Demolition first.'.tr);
    return null;
  }
  final item = await _pick(context, 'Add recovered item'.tr, items, (x) => '${qtyText(x['quantity'])} ${x['unit']}');
  if (item == null || !context.mounted) return null;
  final v = await showForm(context, '${item['label']}', _recoveredFields(item),
      ok: 'Add to bill'.tr,
      preview: (v) => 'All of it was valued at about {0}\n{1}'.trf([rupees(item['estimated_value']), _totalText(numOf(v['price']), 1, 0, v['gst'])]),
      check: (v) => recoveredProblem(v, item));
  return v == null ? null : recoveredLine(v, item);
}

/// Will the bill carry IGST? The first two digits of a GSTIN are the state; the server decides.
bool goesAway(String? shopState, String? gstin) =>
    shopState != null && gstin != null && gstin.length >= 2 && gstin.substring(0, 2) != shopState;

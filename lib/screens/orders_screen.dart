import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../whatsapp.dart';
import 'documents_page.dart' show checkDocument, docType;
import 'expenses_screen.dart' show payMethods, methodWord;
import 'letters_screen.dart' show issueLetter;
import '../lang.dart';

// The stages, the one forward step from each and who may do what are the desktop's
// (ui/orders_screen.py and services/orders_service.py); the server enforces the rules.
List<(String, String)> get orderStatuses => <(String, String)>[
  ('New'.tr, 'draft'),
  ('Confirmed'.tr, 'confirmed'),
  ('In production'.tr, 'in_production'),
  ('Ready'.tr, 'ready'),
  ('Delivered'.tr, 'delivered'),
  ('Cancelled'.tr, 'cancelled'),
];
const _open = ['draft', 'confirmed', 'in_production', 'ready'];
// an order can be billed from the moment it is confirmed with the customer
const _billable = ['confirmed', 'in_production', 'ready', 'delivered'];
Map<String, (String, String)> get _nextStep => <String, (String, String)>{
  'draft': ('confirmed', 'Confirm order'.tr),
  'confirmed': ('in_production', 'Start work'.tr),
  'in_production': ('ready', 'Mark ready'.tr),
  'ready': ('delivered', 'Mark delivered'.tr),
};

String statusWord(Object? s) => orderStatuses.where((x) => x.$2 == s).map((x) => x.$1).firstOrNull ?? '$s';

/// A custom piece's details in one line. The count of photos has its own button.
String specsWords(Map specs) => specs.entries
    .where((e) => e.key != 'photos' && e.value != null && '${e.value}'.isNotEmpty)
    .map((e) => '${e.key}: ${e.value}')
    .join(', ');

/// How many pictures the customer sent with a website request.
int photoCount(Map specs) => int.tryParse('${specs['photos'] ?? 0}') ?? 0;

Color statusColour(Object? s) => switch (s) {
      'draft' => const Color(0xFFD9822B),
      'confirmed' => const Color(0xFF2F6DB5),
      'in_production' => const Color(0xFF6B4FA0),
      'ready' => okGreen,
      'cancelled' => badRed,
      _ => textMuted,
    };

/// What the order is worth: the final amount once set, else the estimate.
double amountOf(Map o) {
  final f = numOf(o['final_amount']);
  return (f > 0 ? f : numOf(o['estimated_amount'])).toDouble();
}

String itemsSummary(Map o) {
  final items = (o['items'] as List?) ?? const [];
  if (items.isEmpty) return '';
  final first = items.first as Map;
  final name = '${first['item_name'] ?? 'Catalogue piece'.tr}';
  final qty = numOf(first['quantity']);
  return '${qty > 1 ? '$qty × ' : ''}$name${items.length > 1 ? '  +{0} more'.trf([items.length - 1]) : ''}';
}

/// Days until the promised date; below zero is late.
int daysLeft(Map o, [DateTime? today]) {
  final now = today ?? DateTime.now();
  final due = DateTime.parse('${o['expected_delivery']}'.split('T').first);
  return (due.difference(DateTime(now.year, now.month, now.day)).inHours / 24).round();
}

String dueWords(int left) {
  if (left < 0) return left == -1 ? '1 day late'.tr : '{0} days late'.trf([-left]);
  return left == 0 ? 'today'.tr : left == 1 ? 'tomorrow'.tr : 'in {0} days'.trf([left]);
}

/// Orders not yet delivered that are late or promised within a week, soonest first.
List<Map> dueSoon(List orders, [DateTime? today]) => [
      for (final o in orders.cast<Map>())
        if (_open.contains(o['status']) && o['expected_delivery'] != null && daysLeft(o, today) <= 7) o,
    ]..sort((a, b) => '${a['expected_delivery']}'.compareTo('${b['expected_delivery']}'));

/// The price the customer pays for a catalogue piece: selling price plus GST.
double priceWithGst(Map item) {
  final p = numOf(item['selling_price']) * (1 + numOf(item['gst_percent']) / 100);
  return (p * 100).round() / 100;
}

/// Customer orders, from the counter and the website. Everyone who sells can look, create
/// and take money; only the owner and manager move stages, edit or cancel.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});
  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  String _status = 'open';
  String? _source;
  String _search = '';
  int _gen = 0;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<List> _load(ApiClient api) async {
    final asked = (_status == 'open' || _status == 'due' || _status == 'all') ? null : _status;
    final query = {
      'status': ?asked,
      'source': ?_source,
      if (_search.isNotEmpty) 'search': _search,
    };
    // a late order may be an old one: look through them all, not the newest 100
    if (_status == 'due') return dueSoon(await api.allRows('/orders/', query));
    final rows = await api.getJson('/orders/', {'limit': '100', ...query}) as List;
    return _status == 'open' ? [for (final o in rows) if (_open.contains(o['status'])) o] : rows;
  }

  Future<void> _new() async {
    final made = await pushScoped<bool>(context, const NewOrderPage());
    if (made == true && mounted) {
      setState(() {
        _status = 'all'; // so the new order is certainly listed
        _gen++;
      });
    }
  }

  Future<void> _details(Map o) async {
    await pushScoped<void>(context, OrderPage(order: Map<String, dynamic>.from(o)));
    if (mounted) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Orders'.tr,
        fab: addFab('New order'.tr, _new),
        body: Loader<List>(
          key: ValueKey('$_gen$_status$_source$_search'),
          load: _load,
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            TextField(
              decoration: InputDecoration(labelText: 'Search order, name or phone'.tr, prefixIcon: Icon(Icons.search)),
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), () {
                  if (mounted) setState(() => _search = v.trim());
                });
              },
            ),
            gap(10),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: 'Show'.tr),
                  items: [
                    DropdownMenuItem(value: 'open', child: Text('Open orders'.tr)),
                    DropdownMenuItem(value: 'due', child: Text('Late and due this week'.tr)),
                    DropdownMenuItem(value: 'all', child: Text('All orders'.tr)),
                    for (final (label, value) in orderStatuses) DropdownMenuItem(value: value, child: Text(label)),
                  ],
                  onChanged: (v) => setState(() => _status = v ?? 'open'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  initialValue: _source,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: 'From'.tr),
                  items: [
                    DropdownMenuItem(value: null, child: Text('Shop and website'.tr)),
                    DropdownMenuItem(value: 'pos', child: Text('Shop only'.tr)),
                    DropdownMenuItem(value: 'web', child: Text('Website only'.tr)),
                  ],
                  onChanged: (v) => setState(() => _source = v),
                ),
              ),
            ]),
            gap(12),
            if (rows.isEmpty) hint(_status == 'due' ? 'Nothing is late or due this week.'.tr : 'No orders here.'.tr),
            for (final o in rows) _card(o as Map),
            if (_status != 'due' && rows.length >= 100) hint('The newest 100.'.tr),
          ]),
        ),
      );

  Widget _card(Map o) {
    var customer = '${o['customer_name'] ?? 'Walk-in'.tr}';
    if (o['customer_phone'] != null) customer += '  ·  ${o['customer_phone']}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RowCard(
        title: '${o['order_number']}${o['source'] == 'web' ? '  🌐' : ''}',
        lines: [
          customer,
          itemsSummary(o),
          '{0} · paid {1} · due {2}'
              '{3}'
              '{4}'.trf([rupees(amountOf(o)), rupees(o['advance_paid']), rupees(o['balance_due']), o['expected_delivery'] != null ? ' · promised {0}'.trf([o['expected_delivery']]) : '', _status == 'due' ? ' (${dueWords(daysLeft(o))})' : '']),
        ],
        trailing: Text(statusWord(o['status']),
            style: TextStyle(color: statusColour(o['status']), fontWeight: FontWeight.w600, fontSize: 12)),
        onTap: () => _details(o),
      ),
    );
  }
}

/// One order: its facts, pieces and payments, and what can be done with it.
class OrderPage extends StatefulWidget {
  const OrderPage({super.key, required this.order});
  final Map<String, dynamic> order;
  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> {
  late Map<String, dynamic> _o = widget.order;

  ApiClient get _api => AppScope.of(context).session.api;
  bool get _manage => AppScope.of(context).session.can('sales:order:update');
  String get _id => '${_o['id']}';
  double get _due => numOf(_o['balance_due']).toDouble();

  /// Run a call that answers with the changed order and show it.
  Future<void> _change(Future<dynamic> Function() call, String done) async {
    await guard(context, () async {
      final r = await call();
      if (mounted) setState(() => _o = Map<String, dynamic>.from(r as Map));
    }, done: done);
  }

  Future<void> _advance() async {
    final step = _nextStep['${_o['status']}'];
    if (step == null) return;
    if (step.$1 == 'delivered' && _due > 0) {
      final ok = await confirm(context, 'Balance still due'.tr,
          '{0} is still due on {1}. Mark it delivered anyway?'.trf([rupees(_due), _o['order_number']]));
      if (!ok || !mounted) return;
    }
    await _change(() => _api.patchJson('/orders/$_id/status', {'status': step.$1}), statusWord(step.$1));
  }

  Future<void> _cancel() async {
    final v = await showForm(context, 'Cancel {0}'.trf([_o['order_number']]),
        [F('reason', 'Why is it cancelled?'.tr, required: true)], ok: 'Cancel order'.tr);
    if (v == null || !mounted) return;
    final reason = '${v['reason']}'.trim();
    if (reason.length < 3) return snack(context, 'Please give a short reason.'.tr);
    final notes = '${_o['notes'] ?? ''}\nCancelled: $reason'.trim();
    await _change(() => _api.patchJson('/orders/$_id/status', {'status': 'cancelled', 'notes': notes}), 'Order cancelled'.tr);
  }

  Future<void> _voidPayment(Map p) async {
    final why = await askWhy(context, 'Cancel this payment?'.tr, 'Why is it cancelled?'.tr);
    if (why == null || !mounted) return;
    await _change(() => _api.postJson('/orders/$_id/payments/${p['id']}/void', {'reason': why}), 'Payment cancelled'.tr);
  }

  Future<void> _pay() async {
    final v = await showForm(context, 'Payment for {0}'.trf([_o['order_number']]), [
      F('amount', 'Amount'.tr, kind: K.money, required: true, initial: _due > 0 ? _due : null, hint: 'Due {0}'.trf([rupees(_due)])),
      F('method', 'How paid'.tr, kind: K.choice, choices: payMethods, initial: 'cash'),
      F('reference', 'Reference'.tr, hint: 'UPI or cheque number (optional)'.tr),
      F('note', 'Note'.tr, hint: 'e.g. advance, second instalment'.tr),
      F('paid_on', 'Date'.tr, kind: K.date, initial: isoDate(DateTime.now())),
    ], ok: 'Record payment'.tr);
    if (v == null || !mounted) return;
    final amount = (v['amount'] as double);
    if (_due > 0 && amount > _due + 0.001) return snack(context, 'That is more than the {0} due.'.trf([rupees(_due)]));
    await _change(
        () => _api.postJson('/orders/$_id/payments', {
              'amount': double.parse(amount.toStringAsFixed(2)),
              'method': v['method'],
              'reference': v['reference'],
              'note': v['note'],
              'paid_on': v['paid_on'],
            }),
        'Payment recorded'.tr);
  }

  Future<void> _edit() async {
    final o = _o;
    final v = await showForm(context, 'Edit {0}'.trf([o['order_number']]), [
      F('estimated_amount', 'Estimate'.tr, kind: K.money, initial: o['estimated_amount']),
      F('final_amount', 'Final amount'.tr, kind: K.money, initial: o['final_amount'], hint: 'The agreed price once finished; empty = use the estimate'.tr),
      F('expected_delivery', 'Promised delivery date'.tr, kind: K.optDate, initial: o['expected_delivery']),
      F('notes', 'Notes'.tr, kind: K.multiline, initial: o['notes']),
    ]);
    if (v == null || !mounted) return;
    double r2(Object? x) => double.parse(numOf(x).toStringAsFixed(2));
    final changes = <String, Object?>{};
    if (r2(v['estimated_amount']) != r2(o['estimated_amount'])) changes['estimated_amount'] = r2(v['estimated_amount']);
    if (r2(v['final_amount']) != r2(o['final_amount'])) changes['final_amount'] = r2(v['final_amount']);
    if (v['expected_delivery'] != o['expected_delivery']) changes['expected_delivery'] = v['expected_delivery'];
    final notes = '${v['notes'] ?? ''}'.trim();
    if (notes != '${o['notes'] ?? ''}') changes['notes'] = notes;
    final paid = numOf(o['advance_paid']);
    if (r2(v['final_amount']) > 0 && r2(v['final_amount']) < paid) {
      return snack(context, 'The final amount is less than the {0} already paid.'.trf([rupees(paid)]));
    }
    if (changes.isEmpty) return;
    await _change(() => _api.patchJson('/orders/$_id', changes), 'Saved'.tr);
  }

  Future<void> _bill() async {
    final billed = _o['invoice_number'];
    if (billed != null) {
      return snack(context, 'Bill {0}. Find it in Bill History.'.trf([billed]));
    }
    final ok = await confirm(
        context,
        'Create the bill'.tr,
        'Make the bill for {0}: {1}?\n\n'
            'Stock is taken off for catalogue pieces, and what the customer has already paid ({2}) '
            'is carried onto the bill. The amount can no longer be changed afterwards.'.trf([_o['order_number'], rupees(amountOf(_o)), rupees(_o['advance_paid'])]),
        ok: 'Create bill'.tr);
    if (!ok || !mounted) return;
    Future<dynamic> make(bool allowNegative) =>
        _api.postJson('/orders/$_id/invoice', {'allow_negative_stock': allowNegative});
    Map? sale;
    try {
      sale = await make(false) as Map;
    } on ApiException catch (e) {
      if (e.status == 401) return;
      if (e.status == 400 && e.message.toLowerCase().contains('stock')) {
        if (!mounted) return;
        final again = await confirm(
            context,
            'Not enough in stock'.tr,
            '{0}\n\nBill it anyway? Use this when the pieces have already left the workshop; '
                'the stock count will go below zero until it is corrected.'.trf([e.message]),
            ok: 'Bill it'.tr);
        if (!again || !mounted) return;
        if (!await guard(context, () async => sale = await make(true) as Map)) return;
      } else {
        if (mounted) snack(context, e.message);
        return;
      }
    }
    if (!mounted || sale == null) return;
    await _change(() => _api.getJson('/orders/$_id'), 'Bill {0} made'.trf([sale!['invoice_number']]));
  }

  Future<void> _photos(int count) async {
    final pictures = <Uint8List>[];
    final got = await guard(context, () async {
      for (var n = 1; n <= count; n++) {
        pictures.add(await _api.getBytes('/orders/$_id/photos/$n'));
      }
    });
    if (!got || !mounted) return;
    await infoSheet(context, "Customer's photos".tr, [
      for (final bytes in pictures)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: InteractiveViewer(child: Image.memory(bytes, errorBuilder: (_, _, _) => hint('This picture could not be opened.'.tr))),
        ),
    ]);
  }

  static const _progressStages = <(String, String)>[
    ('timber_selected', 'Timber selected'),
    ('rough_carving', 'Rough carving'),
    ('hand_finishing', 'Hand finishing'),
    ('polishing', 'Polishing'),
    ('ready', 'Ready'),
    ('dispatch_crating', 'Dispatch / crating'),
  ];

  String _stageLabel(Object? code) =>
      _progressStages.where((e) => e.$1 == code).map((e) => e.$2.tr).firstOrNull ?? '$code';

  Future<void> _addProgressPhoto() async {
    final form = await showForm(
      context,
      'Add progress photo'.tr,
      [
        F('stage', 'Stage'.tr, kind: K.choice, choices: [for (final s in _progressStages) (s.$2.tr, s.$1)], initial: 'rough_carving'),
        F('note', 'Note (optional)'.tr),
      ],
      ok: 'Pick photo'.tr,
    );
    if (form == null || !mounted) return;
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 88);
    if (picked == null || !mounted) return;
    final problem = checkDocument(picked.name, await picked.length());
    if (problem != null) {
      if (mounted) snack(context, problem);
      return;
    }
    final type = docType(picked.name) ?? 'image/jpeg';
    final note = '${form['note'] ?? ''}'.trim();
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    await guard(context, () async {
      await _api.postFile('/orders/$_id/progress-photos', bytes, picked.name, type, {
        'stage': '${form['stage']}',
        if (note.isNotEmpty) 'note': note,
      });
    }, done: 'Progress photo added'.tr);
  }

  Future<void> _progressPhotos() async {
    var rows = <Map<String, dynamic>>[];
    final images = <String, Uint8List>{};
    final ok = await guard(context, () async {
      final raw = await _api.getJson('/orders/$_id/progress-photos') as List;
      rows = raw.cast<Map<String, dynamic>>();
      for (final p in rows) {
        final pid = '${p['id']}';
        images[pid] = await _api.getBytes('/orders/$_id/progress-photos/$pid/image');
      }
    });
    if (!ok || !mounted) return;
    await infoSheet(context, 'Workshop progress'.tr, [
      if (_manage)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.icon(
            onPressed: () async {
              Navigator.of(context).pop();
              await _addProgressPhoto();
            },
            icon: const Icon(Icons.add_a_photo_outlined),
            label: Text('Add progress photo'.tr),
          ),
        ),
      if (rows.isEmpty) hint('No workshop progress photos yet.'.tr),
      for (final p in rows) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                _chip(_stageLabel(p['stage']), textMuted),
                const SizedBox(width: 8),
                Expanded(child: Text('${p['created_at']}'.split('T').first, style: const TextStyle(color: textMuted, fontSize: 12))),
                if (_manage)
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: badRed),
                    onPressed: () async {
                      final pid = '${p['id']}';
                      final deleted = await guard(context, () => _api.deleteJson('/orders/$_id/progress-photos/$pid'), done: 'Removed'.tr);
                      if (deleted && mounted) Navigator.of(context).pop();
                    },
                  ),
              ]),
              if (p['note'] != null && '${p['note']}'.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 4, bottom: 6), child: Text('${p['note']}')),
              if (images['${p['id']}'] != null)
                InteractiveViewer(child: Image.memory(images['${p['id']}']!, errorBuilder: (_, _, _) => hint('This picture could not be opened.'.tr))),
            ],
          ),
        ),
      ],
    ]);
  }

  Widget _chip(String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(border: Border.all(color: c, width: 1.2), borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
      );

  @override
  Widget build(BuildContext context) {
    final o = _o;
    final status = '${o['status']}';
    final isOpen = _open.contains(status);
    final billed = o['invoice_number'];
    final step = _nextStep[status];
    final address = (o['delivery_address'] as Map?) ?? const {};
    final specs = (o['custom_specs'] as Map?) ?? const {};
    final items = (o['items'] as List?) ?? const [];
    final pays = (o['payments'] as List?) ?? const [];
    final who = [
      '${o['customer_name'] ?? 'Walk-in customer'.tr}',
      if (o['customer_phone'] != null) '${o['customer_phone']}',
    ].join('  ·  ');
    return Screen(
      title: '${o['order_number']}',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chip(statusWord(status), statusColour(status)),
          _chip('{0} {1} order'.trf([o['source'] == 'web' ? 'Website'.tr : 'Shop'.tr, o['order_type'] == 'custom' ? 'custom'.tr : 'standard'.tr]), textMuted),
          if (billed != null) _chip('Bill {0}'.trf([billed]), okGreen),
        ]),
        gap(12),
        Text(who, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (address.isNotEmpty)
          Text('Deliver to: {0}'.trf([address.values.where((v) => v != null && '$v'.isNotEmpty).join(', ')]),
              style: const TextStyle(color: textMuted)),
        gap(10),
        kv('Amount'.tr, rupees(amountOf(o))),
        kv('Paid'.tr, rupees(o['advance_paid'])),
        kv('Due'.tr, rupees(o['balance_due']), color: _due > 0 ? badRed : okGreen),
        if (o['expected_delivery'] != null) kv('Promised'.tr, '${o['expected_delivery']}'),
        if (specsWords(specs).isNotEmpty) hint('Specs: {0}'.trf([specsWords(specs)])),
        if (o['notes'] != null && '${o['notes']}'.isNotEmpty) hint('Notes: {0}'.trf([o['notes']])),
        gap(12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (step != null && _manage) FilledButton(onPressed: _advance, child: Text(step.$2)),
          if (status != 'cancelled')
            OutlinedButton(
              onPressed: _due <= 0 && amountOf(o) > 0 ? null : _pay, // nothing left to collect
              child: Text('Record payment'.tr),
            ),
          if (billed != null || _billable.contains(status))
            OutlinedButton(onPressed: _bill, child: Text(billed != null ? 'Open bill'.tr : 'Create bill'.tr)),
          if (status != 'cancelled')
            OutlinedButton(onPressed: _progressPhotos, child: Text('Progress photos'.tr)),
          if (status != 'cancelled' || photoCount(specs) > 0)
            OutlinedButton(
              onPressed: () {
                final items = <(String, VoidCallback)>[
                  if (photoCount(specs) > 0) ("Customer's photos ({0})".trf([photoCount(specs)]), () => _photos(photoCount(specs))),
                  if (status != 'cancelled') ('Confirmation letter'.tr, () => issueLetter(context, 'order_confirmation', order: _o)),
                  if (status != 'cancelled') ('Send on WhatsApp'.tr, () => openWhatsApp(context, o['customer_phone'] as String?, orderMessage(o))),
                  if (isOpen && _manage && billed == null) ('Edit'.tr, _edit),
                  if (isOpen && _manage && billed == null) ('Cancel order'.tr, _cancel),
                ];
                if (items.isNotEmpty) actionSheet(context, '${o['order_number']}', items);
              },
              child: Text('More'.tr),
            ),
        ]),
        gap(16),
        heading('Pieces ordered'.tr),
        if (items.isEmpty) hint('None listed.'.tr),
        for (final l in items.cast<Map>())
          RowCard(
            title: '${l['item_name'] ?? 'Catalogue piece'.tr}',
            lines: ['${l['quantity']} × ${rupees(l['unit_price'])}${l['notes'] != null ? ' · ${l['notes']}' : ''}'],
          ),
        gap(12),
        heading('Payments'.tr),
        if (pays.isEmpty) hint('No payments yet.'.tr),
        for (final p in pays.cast<Map>())
          RowCard(
            title: rupees(p['amount']),
            lines: [
              '${p['paid_on']} · ${methodWord(p['method'])}',
              [p['reference'], p['note']].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
              if (p['voided_at'] != null) 'Cancelled: {0}'.trf(['${p['void_reason'] ?? ''}']),
            ],
            trailing: p['voided_at'] != null
                ? StatusChip('Cancelled'.tr, badRed)
                : (AppScope.of(context).session.can('sales:order:payment_void')
                    ? IconButton(onPressed: () => _voidPayment(p), icon: const Icon(Icons.close, color: badRed))
                    : null),
          ),
      ]),
    );
  }
}

class _PieceLine {
  String? itemId; // null: a custom piece, described in [text]
  final text = TextEditingController();
  final price = TextEditingController();
  int qty = 1;
}

/// A new order: who it is for, what they want (catalogue pieces or a custom piece), the
/// price and the advance. Same checks as the desktop's New order window.
class NewOrderPage extends StatefulWidget {
  const NewOrderPage({super.key});
  @override
  State<NewOrderPage> createState() => _NewOrderPageState();
}

class _NewOrderPageState extends State<NewOrderPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _estimate = TextEditingController();
  final _advance = TextEditingController();
  final _notes = TextEditingController();
  String _kind = 'custom';
  String _method = 'cash';
  DateTime? _date;
  bool _estimateByHand = false;
  bool _busy = false;
  String? _problem;
  List<Map<String, dynamic>>? _catalogue;
  final _lines = [_PieceLine()];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_catalogue == null) _loadCatalogue();
  }

  Future<void> _loadCatalogue() async {
    _catalogue = const [];
    try {
      final items = await AppScope.of(context).session.api.allItems();
      if (mounted) setState(() => _catalogue = items);
    } on ApiException {
      // custom pieces still work without the catalogue
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _estimate, _advance, _notes]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.text.dispose();
      l.price.dispose();
    }
    super.dispose();
  }

  void _recount() {
    if (_estimateByHand) return;
    final total = _lines.fold<double>(0, (a, l) => a + l.qty * (double.tryParse(l.price.text.trim()) ?? 0));
    _estimate.text = total == 0 ? '' : total.toStringAsFixed(2);
  }

  void _picked(_PieceLine l, String? id) {
    setState(() {
      l.itemId = id;
      if (id != null) {
        l.text.clear();
        final item = _catalogue!.firstWhere((i) => i['id'] == id);
        l.price.text = priceWithGst(item).toStringAsFixed(2); // the customer price: GST included
      }
      _recount();
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context, initialDate: _date ?? now, firstDate: now, lastDate: DateTime(now.year + 5));
    if (d != null) setState(() => _date = d);
  }

  Future<void> _create() async {
    final lines = [
      for (final l in _lines)
        {
          'quantity': l.qty,
          'unit_price': double.tryParse(l.price.text.trim()) ?? 0,
          if (l.itemId == null) 'item_name': l.text.text.trim() else 'item_id': l.itemId,
        }
    ];
    final estimate = double.tryParse(_estimate.text.trim()) ?? 0;
    final advance = double.tryParse(_advance.text.trim()) ?? 0;
    final name = _name.text.trim(), phone = _phone.text.trim();
    String? problem;
    if (lines.any((l) => l['item_id'] == null && (l['item_name'] as String).isEmpty)) {
      problem = 'Describe each custom piece, or pick one from the catalogue.'.tr;
    } else if (advance > 0 && estimate > 0 && advance > estimate) {
      problem = 'The advance is more than the estimate.'.tr;
    } else if (phone.isNotEmpty && name.isEmpty) {
      problem = "Enter the customer's name too.".tr;
    }
    if (problem != null) return setState(() => _problem = problem);
    setState(() {
      _problem = null;
      _busy = true;
    });
    final api = AppScope.of(context).session.api;
    final ok = await guard(context, () async {
      final order = <String, Object?>{
        'order_type': _kind,
        'items': lines,
        'estimated_amount': double.parse(estimate.toStringAsFixed(2)),
        'advance_paid': 0, // the advance is recorded as a payment, so it has a date and a method
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        if (_date != null) 'expected_delivery': isoDate(_date!),
      };
      if (phone.isNotEmpty) {
        Object? cust;
        try {
          cust = await api.getJson('/customers/search', {'phone': phone});
        } on ApiException catch (e) {
          if (e.status != 404) rethrow;
        }
        cust ??= await api.postJson('/customers', {'name': name, 'phone': phone, 'address': ''});
        order['customer_id'] = (cust as Map)['id'];
      }
      final created = await api.postJson('/orders/', order) as Map;
      if (advance > 0) {
        await api.postJson('/orders/${created['id']}/payments',
            {'amount': double.parse(advance.toStringAsFixed(2)), 'method': _method, 'note': 'Advance'});
      }
    }, done: 'Order created'.tr);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop(true);
  }

  Widget _lineCard(int i) {
    final l = _lines[i];
    final cat = _catalogue ?? const [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          DropdownButtonFormField<String?>(
            initialValue: l.itemId,
            isExpanded: true,
            decoration: InputDecoration(labelText: 'Piece'.tr),
            items: [
              DropdownMenuItem(value: null, child: Text('Custom piece…'.tr)),
              for (final it in cat) DropdownMenuItem(value: '${it['id']}', child: Text('${it['name']}  (${it['sku'] ?? ''})', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => _picked(l, v),
          ),
          if (l.itemId == null) ...[
            gap(8),
            TextField(
              controller: l.text,
              decoration: InputDecoration(labelText: 'Description'.tr, hintText: 'e.g. Door with Ganesha, 6 ft'.tr),
            ),
          ],
          gap(8),
          Row(children: [
            IconButton(
              onPressed: l.qty > 1 ? () => setState(() { l.qty--; _recount(); }) : null,
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text('${l.qty}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            IconButton(
              onPressed: l.qty < 999 ? () => setState(() { l.qty++; _recount(); }) : null,
              icon: const Icon(Icons.add_circle_outline),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: l.price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Price each (with GST)'.tr, prefixText: '₹'),
                onChanged: (_) => setState(_recount),
              ),
            ),
            if (_lines.length > 1)
              IconButton(
                onPressed: () => setState(() { _lines.removeAt(i); _recount(); }),
                icon: const Icon(Icons.delete_outline, color: badRed),
              ),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'New order'.tr,
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: _name, decoration: InputDecoration(labelText: 'Customer name'.tr)),
          gap(10),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: 'Phone'.tr, hintText: 'finds them if they have ordered before'.tr),
          ),
          gap(10),
          DropdownButtonFormField<String>(isExpanded: true, 
            initialValue: _kind,
            decoration: InputDecoration(labelText: 'Order type'.tr),
            items: [
              DropdownMenuItem(value: 'custom', child: Text('Custom piece (made to order)'.tr)),
              DropdownMenuItem(value: 'standard', child: Text('Standard catalogue pieces'.tr)),
            ],
            onChanged: (v) => setState(() => _kind = v ?? 'custom'),
          ),
          gap(14),
          heading('What they want'.tr),
          for (var i = 0; i < _lines.length; i++) _lineCard(i),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _lines.add(_PieceLine())),
              icon: const Icon(Icons.add),
              label: Text('Add a piece'.tr),
            ),
          ),
          gap(10),
          TextField(
            controller: _estimate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Estimate'.tr, prefixText: '₹'),
            onChanged: (_) => _estimateByHand = true, // typed by hand: stop overwriting it
          ),
          gap(10),
          TextField(
            controller: _advance,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Advance received'.tr, prefixText: '₹'),
          ),
          gap(10),
          DropdownButtonFormField<String>(isExpanded: true, 
            initialValue: _method,
            decoration: InputDecoration(labelText: 'Advance paid by'.tr),
            items: [for (final (label, value) in payMethods) DropdownMenuItem(value: value as String, child: Text(label))],
            onChanged: (v) => setState(() => _method = v ?? 'cash'),
          ),
          gap(10),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.event),
            label: Text(_date == null ? 'Promised delivery date (optional)'.tr : 'Promised {0}'.trf([niceDate(_date!)])),
          ),
          if (_date != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => setState(() => _date = null), child: Text('Clear the date'.tr)),
            ),
          gap(10),
          TextField(
            controller: _notes,
            maxLines: 2,
            decoration: InputDecoration(labelText: 'Notes'.tr, hintText: 'wood, size, motif, anything the carver should know'.tr),
          ),
          if (_problem != null) ...[gap(12), Text(_problem!, style: const TextStyle(color: badRed))],
          gap(16),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: _busy
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text('Create order'.tr),
          ),
        ]),
      );
}

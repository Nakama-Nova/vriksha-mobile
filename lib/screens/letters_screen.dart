import 'dart:async';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../api.dart';
import '../kit.dart';
import '../session.dart';
import '../theme.dart';
import 'expenses_screen.dart' show payMethods;
import 'orders_screen.dart' show amountOf;
import '../lang.dart';

// Kinds, who may issue them and the letterhead fields are the desktop's
// (services/letters_service.py); the server numbers each letter once and enforces the roles.
List<(String, String)> get letterKinds => <(String, String)>[
  ('Quotation'.tr, 'quotation'),
  ('Order confirmation and advance receipt'.tr, 'order_confirmation'),
  ('Purchase receipt (bought piece)'.tr, 'purchase_receipt'),
  ('Certificate of completion'.tr, 'completion_certificate'),
];
Map<String, String> get _kindShort => {
  'quotation': 'Quotation'.tr,
  'order_confirmation': 'Order confirmation'.tr,
  'purchase_receipt': 'Purchase receipt'.tr,
  'completion_certificate': 'Certificate'.tr,
};
List<(String, String)> get _letterhead => <(String, String)>[
  ('name', 'Name'.tr),
  ('tagline', 'Tagline'.tr),
  ('address', 'Address'.tr),
  ('phone', 'Phone'.tr),
  ('email', 'Email'.tr),
  ('gstin', 'GSTIN (leave empty until registered)'.tr),
  ('signatory_name', 'Signed by'.tr),
  ('signatory_title', 'Title'.tr),
  ('footer_note', 'Footer line'.tr),
];

bool mayIssue(Session s, String kind) => s.can('letters:$kind:issue');

String _slug(String kind) => kind.replaceAll('_', '-');

/// Fetch a letter's PDF and hand it to the phone: share it, save it, or print it.
Future<void> openLetterPdf(BuildContext context, Map letter) async {
  final api = AppScope.of(context).session.api;
  try {
    final bytes = await api.getBytes('/letters/${letter['id']}/pdf');
    await Printing.sharePdf(bytes: bytes, filename: '${letter['number']}.pdf');
  } on ApiException catch (e) {
    if (e.status != 401 && context.mounted) snack(context, e.message);
  } catch (_) {
    if (context.mounted) snack(context, 'The letter could not be opened. Try again.'.tr);
  }
}

/// Ask for the details and issue a letter, then open its PDF. [order] / [restoration] fix the
/// letter to that one order or project (the buttons on those screens). Null if cancelled.
Future<Map?> issueLetter(BuildContext context, String kind, {Map? order, Map? restoration}) async {
  final api = AppScope.of(context).session.api;
  Map<String, Object?>? body;
  try {
    switch (kind) {
      case 'quotation':
        body = await pushScoped<Map<String, Object?>>(context, const _QuotationPage());
      case 'order_confirmation':
        List orders = order != null ? [order] : [];
        if (order == null) {
          orders = [for (final o in await api.getJson('/orders/', {'limit': '100'}) as List) if (o['status'] != 'cancelled') o];
          if (orders.isEmpty && context.mounted) {
            snack(context, 'There are no orders to confirm yet.'.tr);
            return null;
          }
        }
        if (!context.mounted) return null;
        final vo = await showForm(context, 'Order confirmation'.tr, [
          F('order_id', 'Order'.tr, kind: K.choice, required: true, initial: order?['id'], choices: [
            for (final o in orders) ('${o['order_number']} · ${o['customer_name'] ?? 'Walk-in'.tr} · ${rupees(amountOf(o))}', '${o['id']}'),
          ]),
          F('notes', 'Notes'.tr, kind: K.multiline, hint: 'optional'.tr),
        ], ok: 'Issue letter'.tr);
        if (vo != null) body = {'order_id': vo['order_id'], 'notes': vo['notes']};
      case 'purchase_receipt':
        final suppliers = await api.getJson('/suppliers/') as List;
        if (!context.mounted) return null;
        final vp = await showForm(context, 'Purchase receipt'.tr, [
          F('supplier_id', 'Seller (a supplier)'.tr, kind: K.choice, choices: [
            ('Not in the list: type the name below'.tr, null),
            for (final s in suppliers) ('${s['name']}', '${s['id']}'),
          ]),
          F('seller_name', 'Seller name'.tr, hint: 'if not a supplier'.tr),
          F('seller_phone', 'Seller phone'.tr, hint: 'optional'.tr),
          F('description', 'What was bought'.tr, required: true),
          F('quantity', 'How many'.tr, kind: K.number, initial: 1),
          F('amount', 'Amount paid'.tr, kind: K.money, required: true),
          F('paid_on', 'Paid on'.tr, kind: K.date),
          F('method', 'How paid'.tr, kind: K.choice, choices: payMethods, initial: 'cash'),
          F('reference', 'Reference'.tr, hint: 'UPI or cheque number (optional)'.tr),
          F('notes', 'Notes'.tr, hint: 'optional'.tr),
        ], ok: 'Issue letter'.tr);
        if (vp != null) {
          if (vp['supplier_id'] == null && vp['seller_name'] == null) {
            if (context.mounted) snack(context, 'Choose the seller, or type the seller name.'.tr);
            return null;
          }
          body = {
            'supplier_id': vp['supplier_id'],
            'seller_name': vp['seller_name'],
            'seller_phone': vp['seller_phone'],
            'description': vp['description'],
            'quantity': (vp['quantity'] is num ? (vp['quantity'] as num).round() : 1).clamp(1, 10000),
            'amount': numOf(vp['amount']).toDouble().toStringAsFixed(2),
            'paid_on': vp['paid_on'],
            'method': vp['method'],
            'reference': vp['reference'],
            'notes': vp['notes'],
          };
        }
      default: // completion_certificate
        List projects = restoration != null ? [restoration] : [];
        if (restoration == null) {
          projects = [
            for (final p in await api.getJson('/restorations', {'status': 'restored'}) as List) if ((p['kind'] ?? 'temple') == 'temple') p
          ];
          if (projects.isEmpty && context.mounted) {
            snack(context, 'No temple restoration is marked Restored yet.'.tr);
            return null;
          }
        }
        if (!context.mounted) return null;
        final vc = await showForm(context, 'Certificate of completion'.tr, [
          F('restoration_id', 'Project'.tr, kind: K.choice, required: true, initial: restoration?['id'], choices: [
            for (final p in projects) ('${p['title']}', '${p['id']}'),
          ]),
          F('work_done', 'Work done'.tr, kind: K.multiline, required: true, hint: 'what was restored'.tr),
          F('completed_on', 'Completed on'.tr, kind: K.date),
          F('notes', 'Notes'.tr, hint: 'optional'.tr),
        ], ok: 'Issue letter'.tr);
        if (vc != null) body = vc;
    }
  } on ApiException catch (e) {
    if (e.status != 401 && context.mounted) snack(context, e.message);
    return null;
  }
  if (body == null || !context.mounted) return null;
  final payload = body;
  Map? letter;
  final ok = await guard(context, () async => letter = await api.postJson('/letters/${_slug(kind)}', payload) as Map);
  if (!ok || letter == null || !context.mounted) return null;
  snack(context, '{0} issued'.trf([letter!['number']]));
  await openLetterPdf(context, letter!);
  return letter;
}

/// Official letters on the shop letterhead: quotation, order confirmation with advance
/// receipt, purchase receipt, completion certificate. Each gets its number once and opens
/// as a PDF; a wrong one is voided, never deleted. The owner edits the letterhead.
class LettersScreen extends StatefulWidget {
  const LettersScreen({super.key});
  @override
  State<LettersScreen> createState() => _LettersScreenState();
}

class _LettersScreenState extends State<LettersScreen> {
  String? _kind;
  String? _status;
  String _search = '';
  int _gen = 0;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _new() async {
    final s = AppScope.of(context).session;
    final kinds = [for (final (label, value) in letterKinds) if (mayIssue(s, value)) (label, value)];
    await actionSheet(context, 'Issue a letter'.tr, [
      for (final (label, value) in kinds)
        (label, () async {
          if (await issueLetter(context, value) != null && mounted) setState(() => _gen++);
        }),
    ]);
  }

  Future<void> _void(Map l) async {
    final v = await showForm(context, 'Void {0}'.trf([l['number']]), [F('reason', 'Why is it wrong?'.tr, required: true, hint: 'It stays on record, marked void'.tr)],
        ok: 'Void letter'.tr);
    if (v == null || !mounted) return;
    final reason = '${v['reason']}'.trim();
    if (reason.length < 3) return snack(context, 'Please give a short reason.'.tr);
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.postJson('/letters/${l['id']}/void', {'reason': reason}), done: 'Letter voided'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _editLetterhead() async {
    final api = AppScope.of(context).session.api;
    Map profile;
    try {
      profile = await api.getJson('/letters/profile') as Map;
    } on ApiException catch (e) {
      if (e.status != 401 && mounted) snack(context, e.message);
      return;
    }
    if (!mounted) return;
    final v = await showForm(context, 'Letterhead'.tr, [
      for (final (key, label) in _letterhead) F(key, label, initial: profile[key], required: key == 'name'),
    ]);
    if (v == null || !mounted) return;
    if (await guard(context, () async => api.putJson('/letters/profile', v), done: 'Letterhead saved'.tr)) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final canIssue = letterKinds.any((k) => mayIssue(session, k.$2));
    return Screen(
      title: 'Letters'.tr,
      fab: canIssue ? addFab('New letter'.tr, _new) : null,
      body: Loader<List>(
        key: ValueKey('$_gen$_kind$_status$_search'),
        load: (api) async => await api.getJson('/letters', {
          'limit': '200',
          'kind': ?_kind,
          'status': ?_status,
          if (_search.isNotEmpty) 'search': _search,
        }) as List,
        builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          hint('Each letter gets its number once. A wrong one is voided, never deleted.'.tr),
          gap(10),
          TextField(
            decoration: InputDecoration(labelText: 'Search number, name or subject'.tr, prefixIcon: Icon(Icons.search)),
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
              child: DropdownButtonFormField<String?>(
                initialValue: _kind,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Kind'.tr),
                items: [
                  DropdownMenuItem(value: null, child: Text('All kinds'.tr)),
                  for (final e in _kindShort.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _kind = v),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String?>(
                initialValue: _status,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Status'.tr),
                items: [
                  DropdownMenuItem(value: null, child: Text('All'.tr)),
                  DropdownMenuItem(value: 'issued', child: Text('Issued'.tr)),
                  DropdownMenuItem(value: 'void', child: Text('Void'.tr)),
                ],
                onChanged: (v) => setState(() => _status = v),
              ),
            ),
          ]),
          if (session.can('letters:profile:write'))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: _editLetterhead, child: Text('Edit the letterhead'.tr)),
            ),
          gap(8),
          if (rows.isEmpty) hint('No letters here.'.tr),
          for (final l in rows.cast<Map>())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: '${l['number']}',
                lines: [
                  '${_kindShort['${l['kind']}'] ?? l['kind_label']} · ${showDate(l['issued_on'])}',
                  '${l['party_name']}',
                  '${l['subject']}',
                ],
                trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (l['amount'] != null) Text(rupees(l['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(l['status'] == 'void' ? 'Void'.tr : 'Issued'.tr,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: l['status'] == 'void' ? badRed : okGreen)),
                ]),
                onTap: () => actionSheet(context, '${l['number']}', [
                  ('Open the PDF'.tr, () => openLetterPdf(context, l)),
                  if (session.can('letters:letter:void') && l['status'] != 'void') ('Void this letter'.tr, () => _void(l)),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

class _QLine {
  final text = TextEditingController();
  final price = TextEditingController();
  int qty = 1;
}

/// A quotation: who it is for, what is quoted, how long it stays valid. Pops with the body
/// for POST /letters/quotation.
class _QuotationPage extends StatefulWidget {
  const _QuotationPage();
  @override
  State<_QuotationPage> createState() => _QuotationPageState();
}

class _QuotationPageState extends State<_QuotationPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _subject = TextEditingController();
  final _days = TextEditingController(); // empty: the shop's usual number of days
  final _notes = TextEditingController();
  final _lines = [_QLine()];
  String? _problem;

  @override
  void dispose() {
    for (final c in [_name, _phone, _address, _subject, _days, _notes]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.text.dispose();
      l.price.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final lines = [
      for (final l in _lines)
        if (l.text.text.trim().isNotEmpty)
          {'description': l.text.text.trim(), 'quantity': l.qty, 'unit_price': (double.tryParse(l.price.text.trim()) ?? 0).toStringAsFixed(2)},
    ];
    final days = int.tryParse(_days.text.trim());
    if (_name.text.trim().isEmpty) return setState(() => _problem = 'Enter who the quotation is for.'.tr);
    if (lines.isEmpty) return setState(() => _problem = 'Describe at least one piece.'.tr);
    if (_days.text.trim().isNotEmpty && (days == null || days < 1 || days > 365)) return setState(() => _problem = 'Valid for 1 to 365 days.'.tr);
    String? nz(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    Navigator.of(context).pop(<String, Object?>{
      'party_name': _name.text.trim(),
      'party_phone': nz(_phone),
      'party_address': nz(_address),
      'subject': nz(_subject),
      'lines': lines,
      'valid_days': ?days,
      'notes': nz(_notes),
    });
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Quotation'.tr,
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: _name, decoration: InputDecoration(labelText: 'For (name)'.tr)),
          gap(10),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'Phone'.tr)),
          gap(10),
          TextField(controller: _address, decoration: InputDecoration(labelText: 'Address'.tr)),
          gap(10),
          TextField(controller: _subject, decoration: InputDecoration(labelText: 'Subject'.tr, hintText: 'e.g. Teak door with Ganesha'.tr)),
          gap(14),
          heading('What is quoted'.tr),
          for (var i = 0; i < _lines.length; i++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  TextField(controller: _lines[i].text, decoration: InputDecoration(labelText: 'Description'.tr)),
                  gap(8),
                  Row(children: [
                    IconButton(
                      onPressed: _lines[i].qty > 1 ? () => setState(() => _lines[i].qty--) : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('${_lines[i].qty}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    IconButton(onPressed: () => setState(() => _lines[i].qty++), icon: const Icon(Icons.add_circle_outline)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _lines[i].price,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: 'Price each'.tr, prefixText: '₹'),
                      ),
                    ),
                    if (_lines.length > 1)
                      IconButton(onPressed: () => setState(() => _lines.removeAt(i)), icon: const Icon(Icons.delete_outline, color: badRed)),
                  ]),
                ]),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _lines.add(_QLine())),
              icon: const Icon(Icons.add),
              label: Text('Add a line'.tr),
            ),
          ),
          gap(10),
          TextField(
            controller: _days,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: 'Valid for (days)'.tr, hintText: 'Empty: the usual'.tr),
          ),
          gap(10),
          TextField(controller: _notes, maxLines: 2, decoration: InputDecoration(labelText: 'Notes'.tr)),
          if (_problem != null) ...[gap(12), Text(_problem!, style: const TextStyle(color: badRed))],
          gap(16),
          FilledButton(onPressed: _submit, child: Text('Issue letter'.tr)),
        ]),
      );
}

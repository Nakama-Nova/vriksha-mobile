import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../session.dart';
import '../theme.dart';
import '../whatsapp.dart';
import 'expenses_screen.dart' show methodWord;
import 'history_screen.dart' show isCancelled, payColour, payWord, refundEstimate;
import 'places_screen.dart' show qtyText;
import '../lang.dart';
import 'eway_page.dart';

/// How a bill can be paid (the server accepts only these), and how a refund can be made.
List<(String, Object?)> get billMethods => <(String, Object?)>[
  ('Cash'.tr, 'cash'), ('UPI'.tr, 'upi'), ('Card'.tr, 'card'), ('Bank transfer'.tr, 'bank'), ('Cheque'.tr, 'cheque'),
];
List<(String, Object?)> get refundMethods => <(String, Object?)>[...billMethods, ('Store credit'.tr, 'store_credit')];

/// What deleting a bill does, in the desktop's words.
String deleteNote(Map sale) =>
    'Amount {0}.\n\n'
    '• Every piece on it goes back to the shelf, in the place it was sold from.\n'
    '• The bill stays in Bill History, marked Cancelled, with your reason.\n'
    '• Sales, profit and the books stop counting it.\n'
    '• A bill made from an order lets that order be billed again.\n\n'
    'This cannot be undone. To change what was sold, delete this bill and make a new one.'.trf([rupees(sale['total_amount'])]);

/// How many of a bill line can still come back.
int leftToReturn(Map item, Map? returned) =>
    math.max(0, numOf(item['quantity']).toInt() - numOf(returned?['${item['id']}']).toInt());

/// One bill: what was sold, what was paid, and (by what the person may do) take a payment,
/// take a wrong one off, take goods back, open the PDF or delete the bill.
class BillPage extends StatefulWidget {
  const BillPage({super.key, required this.sale});
  final Map sale;
  @override
  State<BillPage> createState() => _BillPageState();
}

class _BillPageState extends State<BillPage> {
  int _gen = 0;

  Session get _s => AppScope.of(context).session;
  String get _id => '${widget.sale['id']}';

  Future<(Map, List, List)> _load(ApiClient api) async {
    // Fresh, so what was already paid or returned is right.
    final sale = await api.getJson('/sales/$_id') as Map;
    final items = await api.getJson('/sales/$_id/items') as List;
    final returns = await api.getJson('/sales/$_id/returns') as List;
    return (sale, items, returns);
  }

  /// Run a change; on success show the bill again as the server now has it.
  Future<bool> _change(Future<void> Function() call, String done) async {
    final ok = await guard(context, call, done: done);
    if (ok && mounted) setState(() => _gen++);
    return ok;
  }

  Future<void> _addPayment(Map sale) async {
    final due = numOf(sale['balance_due']).toDouble();
    final v = await showForm(context, 'Payment for {0}'.trf([sale['invoice_number']]), [
      F('amount', 'Amount received'.tr, kind: K.money, required: true, initial: due > 0 ? due : null, hint: 'Still to pay {0}'.trf([rupees(due)])),
      F('method', 'How paid'.tr, kind: K.choice, choices: billMethods, initial: 'cash'),
      F('reference', 'Reference'.tr, hint: 'UPI or cheque number (optional)'.tr),
    ], ok: 'Add payment'.tr);
    if (v == null || !mounted) return;
    await _change(
        () async => await _s.api.postJson('/sales/$_id/payments', {
              'amount': double.parse((v['amount'] as double).toStringAsFixed(2)),
              'method': v['method'],
              'reference': v['reference'],
            }),
        'Payment added'.tr);
  }

  Future<void> _voidPayment(Map payment) async {
    final v = await showForm(
        context, 'Take payment off'.tr, [F('reason', 'Why? (kept on record)'.tr, required: true)],
        ok: 'Take it off'.tr);
    if (v == null || !mounted) return;
    await _change(
        () async => await _s.api.postJson('/sales/$_id/payments/${payment['id']}/void', {'reason': '${v['reason']}'}),
        'Payment taken off'.tr);
  }

  Future<void> _return(Map sale, List items) async {
    final body = await pushScoped<Map<String, Object?>>(context, ReturnPage(sale: sale, items: items));
    if (body == null || !mounted) return;
    Map? note;
    if (!await _change(() async => note = await _s.api.postJson('/sales/$_id/returns', body) as Map?, 'Credit note made'.tr)) {
      return;
    }
    final number = note?['credit_note_number'];
    if (!mounted) return;
    snack(
        context,
        'Credit note {0} for {1} was made.'
        '{2}'.trf([number, rupees(note?['refund_amount']), note?['restocked'] == true ? ' The goods are back in stock.'.tr : '']));
    if (number != null && mounted && _s.can('sales:credit_note:read')) await openPdf(context, '/returns/$number/pdf', '$number');
  }

  Future<void> _delete(Map sale) async {
    if (!await confirm(context, 'Delete bill {0}?'.trf([sale['invoice_number']]), deleteNote(sale), ok: 'Go on'.tr)) return;
    if (!mounted) return;
    final v = await showForm(context, 'Delete bill'.tr,
        [F('reason', 'Reason'.tr, required: true, hint: 'Why? e.g. wrong item, billed twice'.tr)],
        ok: 'Delete bill'.tr);
    if (v == null || !mounted) return;
    final reason = '${v['reason']}'.trim();
    if (reason.length < 3) return snack(context, 'Please say why, in a few words, so the history makes sense.'.tr);
    await _change(() async => await _s.api.deleteJson('/sales/$_id', {'reason': reason}),
        'Bill {0} was deleted. Its stock is back on the shelf.'.trf([sale['invoice_number']]));
  }

  Widget _pill(String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(border: Border.all(color: c, width: 1.2), borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
      );

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Bill {0}'.trf([widget.sale['invoice_number'] ?? '']),
        body: Loader<(Map, List, List)>(
          key: ValueKey(_gen),
          load: _load,
          builder: (c, d, reload) {
            final (sale, items, returns) = d;
            final s = _s;
            final cancelled = isCancelled(sale);
            final due = numOf(sale['balance_due']).toDouble();
            final payments = ((sale['payments'] as List?) ?? const []).cast<Map>();
            final returned = sale['returned_quantities'] as Map?;
            final canReturn = !cancelled && items.any((i) => leftToReturn(i as Map, returned) > 0);
            var before = 0.0;
            for (final i in items) {
              before += numOf(i['price_at_sale']).toDouble() * numOf(i['quantity']).toDouble();
            }
            final tax = numOf(sale['tax_total']).toDouble();
            final discount = numOf(sale['discount']).toDouble();
            return ListView(padding: const EdgeInsets.all(16), children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                _pill(payWord(sale), payColour(sale)),
                if (sale['payment_method'] != null) _pill(methodWord(sale['payment_method']), textMuted),
              ]),
              gap(4),
              kv('Date'.tr, showDate(sale['created_at'])),
              if (cancelled) hint('This bill was deleted (cancelled).'.tr),
              heading('What was sold'.tr),
              if (items.isEmpty) hint('No items found for this bill.'.tr),
              for (final i in items.cast<Map>())
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${i['item_name'] ?? 'Item'.tr}'),
                  subtitle: Text(
                      '${qtyText(i['quantity'])} × ${rupees(i['price_at_sale'])}'
                      '${_lineGst(i) > 0 ? '  + GST {0}% {1}'.trf([qtyText(i['gst_percent']), rupees(_lineGst(i))]) : ''}'),
                  trailing: Text(rupees(i['total_price']), style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              const Divider(),
              kv(tax > 0 ? 'Subtotal (before GST)'.tr : 'Subtotal'.tr, rupees(before)),
              if (tax > 0)
                kv(
                    'GST'.tr,
                    items.cast<Map>().any((i) => numOf(i['igst_amount']) > 0)
                        ? '{0}  (IGST)'.trf([rupees(tax)])
                        : '{0}  (CGST {1} + SGST {2})'.trf([rupees(tax), rupees(tax / 2), rupees(tax / 2)])),
              if (discount > 0) kv('Discount'.tr, '-${rupees(discount)}'),
              kv('Total'.tr, rupees(sale['total_amount'])),
              if (sale['amount_paid'] != null) kv('Paid'.tr, '{0}  ·  still to pay {1}'.trf([rupees(sale['amount_paid']), rupees(due)])),
              if (numOf(sale['returned_total']) > 0) kv('Returned'.tr, '-${rupees(sale['returned_total'])}'),
              if (payments.isNotEmpty) heading('Payments'.tr),
              for (final p in payments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${methodWord(p['method'])}  ${rupees(p['amount'])}',
                      style: TextStyle(decoration: p['voided_at'] != null ? TextDecoration.lineThrough : null)),
                  subtitle: Text([
                    showDate(p['paid_on'] ?? p['created_at']),
                    if ('${p['reference'] ?? ''}'.isNotEmpty) '${p['reference']}',
                    if (p['voided_at'] != null) 'Taken off: {0}'.trf([p['void_reason'] ?? '']),
                  ].join('  ·  ')),
                  trailing: p['voided_at'] == null && !cancelled && s.can('sales:payment:void')
                      ? TextButton(onPressed: () => _voidPayment(p), child: Text('Take off'.tr))
                      : null,
                ),
              if (returns.isNotEmpty) heading('Credit notes'.tr),
              for (final r in returns.cast<Map>())
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${r['credit_note_number']}'),
                  subtitle: Text('${showDate(r['created_at'])}  ·  ${methodWord(r['refund_method'])}  ·  ${r['reason']}'),
                  trailing: Text(rupees(r['refund_amount']), style: const TextStyle(fontWeight: FontWeight.w600)),
                  onTap: s.can('sales:credit_note:read') ? () => openPdf(context, '/returns/${r['credit_note_number']}/pdf', '${r['credit_note_number']}') : null,
                ),
              gap(14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (s.can('sales:invoice:read') && sale['invoice_number'] != null)
                  OutlinedButton(
                      onPressed: () => openPdf(context, '/invoices/${sale['invoice_number']}/pdf', '${sale['invoice_number']}'),
                      child: Text('Open the bill PDF'.tr)),
                if (!cancelled)
                  OutlinedButton(
                      onPressed: () => sendBillOnWhatsApp(context, s.api, sale, items: items),
                      child: Text('Send on WhatsApp'.tr)),
                if (!cancelled && items.any((i) => i['timber_unit'] != null) && s.can('sales:sale:read'))
                  OutlinedButton(
                      onPressed: () => pushScoped<void>(context, EwayPage(saleId: '${sale['id']}', canEdit: s.can('sales:sale:create'))),
                      child: Text('E-way bill'.tr)),
                if (!cancelled && due > 0 && s.can('sales:payment:add'))
                  FilledButton(onPressed: () => _addPayment(sale), child: Text('Add payment'.tr)),
                if (canReturn && s.can('sales:sale:return'))
                  OutlinedButton(onPressed: () => _return(sale, items), child: Text('Return goods'.tr)),
                if (!cancelled && s.can('sales:sale:delete'))
                  OutlinedButton(
                      onPressed: () => _delete(sale),
                      style: OutlinedButton.styleFrom(foregroundColor: badRed),
                      child: Text('Delete bill'.tr)),
              ]),
              gap(24),
            ]);
          },
        ),
      );
}

/// Goods coming back from a bill: how many of each, why, and how to refund. Pops with the
/// body for POST /sales/{id}/returns; the server works out the real refund.
class ReturnPage extends StatefulWidget {
  const ReturnPage({super.key, required this.sale, required this.items});
  final Map sale;
  final List items;
  @override
  State<ReturnPage> createState() => _ReturnPageState();
}

class _ReturnPageState extends State<ReturnPage> {
  late final List<int> _back = List.filled(widget.items.length, 0);
  final _reason = TextEditingController();
  String _method = 'cash';
  bool _restock = true;
  String? _problem;

  Map? get _returned => widget.sale['returned_quantities'] as Map?;
  int get _count => _back.fold(0, (a, b) => a + b);

  double get _refund => refundEstimate([
        for (var i = 0; i < widget.items.length; i++)
          (widget.items[i]['total_price'], numOf(widget.items[i]['quantity']).toInt(), _back[i]),
      ],
          // newer bills have the discount already off each line's total
          widget.items.any((i) => i['discount'] != null) ? 0 : widget.sale['discount']);

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    if (_count == 0) return setState(() => _problem = 'Choose what came back.'.tr);
    if (_reason.text.trim().isEmpty) return setState(() => _problem = 'Say why it is coming back.'.tr);
    Navigator.pop(context, <String, Object?>{
      'items': [
        for (var i = 0; i < widget.items.length; i++)
          if (_back[i] > 0) {'sale_item_id': '${widget.items[i]['id']}', 'quantity': _back[i]},
      ],
      'reason': _reason.text.trim(),
      'refund_method': _method,
      'restock': _restock,
    });
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Return: {0}'.trf([widget.sale['invoice_number'] ?? '']),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          heading('How many of each came back?'.tr),
          for (var i = 0; i < widget.items.length; i++) _line(i),
          gap(10),
          DropdownButtonFormField<String>(isExpanded: true, 
            initialValue: _method,
            decoration: InputDecoration(labelText: 'Refund by'.tr),
            items: [for (final (label, value) in refundMethods) DropdownMenuItem(value: value as String, child: Text(label))],
            onChanged: (v) => setState(() => _method = v ?? 'cash'),
          ),
          gap(10),
          TextField(
            controller: _reason,
            decoration: InputDecoration(labelText: 'Why is it coming back? (required)'.tr),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _restock,
            onChanged: (v) => setState(() => _restock = v ?? true),
            title: Text('Put the goods back in stock (untick if damaged)'.tr),
          ),
          if (_count > 0) Text('About {0} back to the customer'.trf([rupees(_refund)]), style: const TextStyle(fontWeight: FontWeight.w600)),
          if (_problem != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_problem!, style: const TextStyle(color: badRed))),
          gap(14),
          FilledButton(onPressed: _count > 0 ? _submit : null, child: Text('Make credit note'.tr)),
          gap(24),
        ]),
      );

  Widget _line(int i) {
    final it = widget.items[i] as Map;
    final left = leftToReturn(it, _returned);
    final done = numOf(_returned?['${it['id']}']).toInt();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('${it['item_name'] ?? 'Item'.tr}'),
      subtitle: Text('Sold {0}{1}'.trf([qtyText(it['quantity']), done > 0 ? '  ·  already returned {0}'.trf([done]) : ''])),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          onPressed: _back[i] > 0 ? () => setState(() => _back[i]--) : null,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        SizedBox(width: 24, child: Text('${_back[i]}', textAlign: TextAlign.center)),
        IconButton(
          onPressed: _back[i] < left ? () => setState(() => _back[i]++) : null,
          icon: const Icon(Icons.add_circle_outline),
        ),
      ]),
    );
  }
}

num _lineGst(Map i) => numOf(i['cgst_amount']) + numOf(i['sgst_amount']) + numOf(i['igst_amount']);

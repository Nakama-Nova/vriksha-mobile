import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'kit.dart';
import 'screens/orders_screen.dart' show amountOf, itemsSummary;
import 'lang.dart';

/// The bill in a few lines, in the desktop's words.
String billMessage(Map sale, List items, {String? name}) {
  final lines = <String>[
    'Namaste${name == null || name.isEmpty ? '' : ' $name'}, thank you for shopping with Vriksha Studios.',
    '',
    'Bill ${sale['invoice_number']}, ${showDate(sale['created_at'])}',
    for (final i in items.take(15).cast<Map>())
      // timber is priced per billed unit (cft, kg...), not per piece
      '${i['item_name'] ?? 'Item'} x ${_qty(i['timber_qty'] ?? i['quantity'])}: ${rupees(i['total_price'])}',
    if (items.length > 15) 'and ${items.length - 15} more items',
    if (numOf(sale['discount']) > 0) 'Discount: ${rupees(sale['discount'])}',
    'Total: ${rupees(sale['total_amount'])}',
    if (numOf(sale['balance_due']) > 0) 'Still to pay: ${rupees(sale['balance_due'])}',
  ];
  return lines.join('\n');
}

String _qty(Object? v) {
  final n = numOf(v);
  return n == n.roundToDouble() ? '${n.round()}' : '$n';
}

/// WhatsApp with the message typed in. With no usable number, WhatsApp asks whom to send it to.
Uri whatsappLink(String? phone, String text) {
  var digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.length == 10) digits = '91$digits';
  return Uri.parse('https://wa.me/${digits.length >= 11 ? digits : ''}?text=${Uri.encodeComponent(text)}');
}

const _orderOpenings = {
  'draft': 'here are the details of your order {n} with Vriksha Studios.',
  'confirmed': 'your order {n} with Vriksha Studios is confirmed.',
  'in_production': 'we have started work on your order {n} at Vriksha Studios.',
  'ready': 'your order {n} is ready at Vriksha Studios.',
  'delivered': 'thank you for your order {n} from Vriksha Studios.',
};

String _greet(Object? name) => 'Namaste${name == null || '$name'.isEmpty ? '' : ' $name'}';

/// Where the order stands and what is left to pay.
String orderMessage(Map o) {
  final opening = (_orderOpenings[o['status']] ?? _orderOpenings['draft']!).replaceAll('{n}', '${o['order_number']}');
  final summary = itemsSummary(o);
  return [
    '${_greet(o['customer_name'])}, $opening',
    '',
    if (summary.isNotEmpty) summary,
    if (amountOf(o) > 0) 'Amount: ${rupees(amountOf(o))}',
    if (numOf(o['advance_paid']) > 0) 'Paid: ${rupees(o['advance_paid'])}',
    if (numOf(o['balance_due']) > 0) 'Still to pay: ${rupees(o['balance_due'])}',
    if (o['expected_delivery'] != null && o['status'] != 'ready' && o['status'] != 'delivered')
      'Expected by: ${o['expected_delivery']}',
  ].join('\n');
}

/// The price only: what it costs us and the profit are never sent.
String estimateMessage(Map e) {
  final total = rupees(e['total']);
  var price = e['direction'] == 'we_pay' ? 'We can pay you $total' : 'Price: $total';
  if (numOf(e['gst_amount']) > 0) price += ' (including GST)';
  return [
    '${_greet(e['party_name'])}, here is our estimate from Vriksha Studios.',
    '',
    '${e['title']} (${e['number']})',
    price,
    if (e['valid_days'] != null) 'Valid for ${e['valid_days']} days.',
  ].join('\n');
}

/// Opens the chat with the message typed in; nothing is sent until the person presses send.
Future<void> openWhatsApp(BuildContext c, String? phone, String text) async {
  if (!await launchUrl(whatsappLink(phone, text), mode: LaunchMode.externalApplication) && c.mounted) {
    snack(c, 'Could not open WhatsApp.'.tr);
  }
}

/// Opens the buyer's chat with the bill typed in; nothing is sent until the person presses send.
/// The buyer is looked up from the bill when the screen does not already know them.
Future<void> sendBillOnWhatsApp(BuildContext c, ApiClient api, Map sale, {List? items, String? name, String? phone}) async {
  try {
    items ??= await api.getJson('/sales/${sale['id']}/items') as List;
    if (phone == null && sale['customer_id'] != null) {
      try {
        final buyer = await api.getJson('/customers/${sale['customer_id']}') as Map;
        name = buyer['name'] as String?;
        phone = buyer['phone'] as String?;
      } on ApiException {
        // not allowed to read buyers: WhatsApp will ask whom to send it to
      }
    }
    if (c.mounted) await openWhatsApp(c, phone, billMessage(sale, items, name: name));
  } on ApiException catch (e) {
    if (e.status != 401 && c.mounted) snack(c, e.message);
  }
}

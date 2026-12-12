import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'kit.dart';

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
    final opened = await launchUrl(whatsappLink(phone, billMessage(sale, items, name: name)),
        mode: LaunchMode.externalApplication);
    if (!opened && c.mounted) snack(c, 'Could not open WhatsApp.');
  } on ApiException catch (e) {
    if (e.status != 401 && c.mounted) snack(c, e.message);
  }
}

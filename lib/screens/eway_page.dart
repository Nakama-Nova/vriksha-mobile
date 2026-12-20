import 'package:flutter/material.dart';

import '../kit.dart';
import '../theme.dart';
import '../lang.dart';

const ewayStates = [
  ('Karnataka', '29'), ('Kerala', '32'), ('Tamil Nadu', '33'), ('Andhra Pradesh', '37'), ('Telangana', '36'),
  ('Maharashtra', '27'), ('Odisha', '21'), ('Goa', '30'), ('Puducherry', '34'),
];

/// Does this bill's timber need an e-way bill, and what goes on it. The JSON file is uploaded on the
/// government site; the number it gives back is kept here.
class EwayPage extends StatefulWidget {
  const EwayPage({super.key, required this.saleId, required this.canEdit});
  final String saleId;
  final bool canEdit;
  @override
  State<EwayPage> createState() => _EwayPageState();
}

class _EwayPageState extends State<EwayPage> {
  int _gen = 0;

  Future<void> _edit(Map e) async {
    final code = '${e['to_state'] ?? ''}';
    final v = await showForm(context, 'Goods and vehicle'.tr, [
      F('to_state', 'Going to'.tr, kind: K.choice, initial: code, choices: [
        for (final s in ewayStates) (s.$1.tr, s.$2),
        if (code.isNotEmpty && !ewayStates.any((s) => s.$2 == code)) ('State {0}'.trf([code]), code),
      ]),
      F('vehicle_no', 'Vehicle number'.tr, initial: e['vehicle_no'], hint: 'e.g. KA01AB1234'.tr),
      F('distance_km', 'Distance (km)'.tr, kind: K.number, initial: e['distance_km']),
      F('eway_bill_no', 'E-way bill number'.tr, initial: e['eway_bill_no'], hint: '12 digits, once you have it'.tr),
    ]);
    if (v == null || !mounted) return;
    final body = <String, Object?>{
      'to_state': v['to_state'],
      'vehicle_no': v['vehicle_no'],
      'distance_km': v['distance_km'] is num && (v['distance_km'] as num) > 0 ? (v['distance_km'] as num).toInt() : null,
      'eway_bill_no': v['eway_bill_no'],
    };
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.putJson('/sales/${widget.saleId}/eway', body), done: 'Saved'.tr)) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'E-way bill'.tr,
        body: Loader<Map>(
          key: ValueKey(_gen),
          load: (api) async => await api.getJson('/sales/${widget.saleId}/eway') as Map,
          builder: (c, e, reload) => ListView(padding: const EdgeInsets.all(16), children: [
            hint(e['needed'] == true
                ? 'This bill needs an e-way bill: the goods are worth more than {0}.'.trf([rupees(e['limit'], dp: 0)])
                : 'No e-way bill is needed: the goods are within {0}. Make one anyway if you want to.'.trf([rupees(e['limit'], dp: 0)])),
            gap(),
            for (final w in (e['warnings'] as List? ?? const []))
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('$w', style: const TextStyle(color: badRed))),
            kv('Bill'.tr, '${e['invoice_number']}'),
            kv('To'.tr, '${e['to_name'] ?? '-'}'),
            kv('Their GSTIN'.tr, '${e['to_gstin'] ?? '-'}'),
            kv('Bill value'.tr, rupees(e['value'])),
            kv('Taxable value'.tr, rupees(e['taxable'])),
            kv(e['between_states'] == true ? 'IGST'.tr : 'CGST + SGST'.tr,
                rupees(e['between_states'] == true ? e['igst'] : numOf(e['cgst']) + numOf(e['sgst']))),
            heading('Goods'.tr),
            for (final l in (e['lines'] as List? ?? const []).cast<Map>())
              RowCard(title: '${l['name']}', lines: [
                'HSN {0} · {1} {2} · GST {3}%'.trf([l['hsn'] ?? '-', numOf(l['quantity']), l['unit'] ?? '', numOf(l['gst_percent'])]),
                rupees(l['taxable']),
              ]),
            heading('With the goods'.tr),
            kv('Vehicle'.tr, '${e['vehicle_no'] ?? '-'}'),
            kv('Distance'.tr, e['distance_km'] == null ? '-' : '${e['distance_km']} km'),
            kv('E-way bill number'.tr, '${e['eway_bill_no'] ?? '-'}'),
            gap(),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (widget.canEdit) FilledButton(onPressed: () => _edit(e), child: Text('Enter vehicle and number'.tr)),
              OutlinedButton(
                  onPressed: () => shareFile(c, '/sales/${widget.saleId}/eway/file', 'eway-${e['invoice_number']}.json', 'application/json'),
                  child: Text('Get the file to upload'.tr)),
            ]),
            gap(),
            hint('Upload the file on ewaybillgst.gov.in, then type the 12-digit number it gives you here.'.tr),
          ]),
        ),
      );
}

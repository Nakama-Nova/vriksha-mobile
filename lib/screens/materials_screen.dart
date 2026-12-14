import 'package:flutter/material.dart';

import '../kit.dart';
import 'stock_screen.dart' show showMovements;
import '../lang.dart';

/// Materials: timber and other raw materials with their stock and price.
class MaterialsScreen extends StatefulWidget {
  const MaterialsScreen({super.key});
  @override
  State<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends State<MaterialsScreen> {
  int _gen = 0;

  Future<void> _save([Map? m]) async {
    final v = await showForm(context, m == null ? 'Add material'.tr : 'Edit material'.tr, [
      F('name', 'Name'.tr, initial: m?['name'], required: true, hint: 'e.g. Teak plank'.tr),
      F('unit', 'Unit'.tr, initial: m?['unit'], required: true, hint: 'cft, kg, sheet, pcs'.tr),
      F('current_price', 'Price per unit'.tr, kind: K.money, initial: m?['current_price']),
      if (m == null) F('stock', 'Opening stock'.tr, kind: K.number, initial: 0),
    ]);
    if (v == null || !mounted) return;
    final body = {...v, 'current_price': v['current_price'] ?? 0, if (m == null) 'stock': v['stock'] ?? 0};
    final api = AppScope.of(context).session.api;
    if (await guard(
        context,
        () async => m == null ? api.postJson('/raw-materials/', body) : api.patchJson('/raw-materials/${m['id']}', body),
        done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _adjust(Map m) async {
    final v = await showForm(
        context,
        'Adjust stock: {0}'.trf([m['name']]),
        [
          F('change', 'Change in {0} (+ adds, − removes)'.trf([m['unit'] ?? 'units']), kind: K.number, required: true),
          F('notes', 'Reason'.tr),
        ],
        ok: 'Apply'.tr);
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(
        context,
        () async => api.postJson(
            '/raw-materials/${m['id']}/adjust', {'quantity_change': v['change'], 'notes': v['notes'] ?? ''}),
        done: 'Stock updated'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _delete(Map m) async {
    if (!await confirm(context, 'Delete material'.tr, 'Delete {0}?'.trf([m['name']]), ok: 'Delete'.tr) || !mounted) return;
    if (await guard(context, () async => AppScope.of(context).session.api.deleteJson('/raw-materials/${m['id']}'),
        done: 'Deleted'.tr)) {
      setState(() => _gen++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owner = AppScope.of(context).session.can('inventory:raw_material:delete');
    return Screen(
      title: 'Materials'.tr,
      fab: addFab('Add material'.tr, _save),
      body: Loader<List>(
        key: ValueKey(_gen),
        load: (api) async => (await api.getJson('/raw-materials/', {'limit': '100'})) as List,
        builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          if (rows.isEmpty) hint('No materials yet.'.tr),
          for (final m in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: '${m['name']}',
                lines: ['${rupees(m['current_price'])} per ${m['unit'] ?? 'unit'}'],
                trailing: Text('${numOf(m['stock'])} ${m['unit'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => actionSheet(context, '${m['name']}', [
                  ('Adjust stock'.tr, () => _adjust(m)),
                  ('Stock history'.tr, () => showMovements(context, 'History: {0}'.trf([m['name']]), 'raw_material_id', '${m['id']}')),
                  ('Edit'.tr, () => _save(m)),
                  if (owner) ('Delete'.tr, () => _delete(m)),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

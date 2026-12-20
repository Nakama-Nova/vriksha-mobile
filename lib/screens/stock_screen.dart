import 'package:flutter/material.dart';

import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../lang.dart';
import 'product_photos.dart';

Map<String, String> get movementWords => {
  'adjustment': 'Manual change'.tr,
  'raw_in': 'Received'.tr,
  'raw_consumed': 'Used in production'.tr,
  'finished_in': 'Made'.tr,
  'finished_out': 'Sold'.tr,
};

/// Stock ledger rows for a product or raw material (shared with Materials).
Future<void> showMovements(BuildContext c, String title, String param, String id) async {
  final api = AppScope.of(c).session.api;
  List rows = [];
  final ok = await guard(c, () async {
    rows = await api.getJson('/inventory/movements', {param: id, 'limit': '100'}) as List;
  });
  if (!ok || !c.mounted) return;
  await infoSheet(c, title, [
    if (rows.isEmpty) hint('Nothing recorded yet.'.tr),
    for (final r in rows)
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(movementWords[r['movement_type']] ?? '${r['movement_type']}'),
        subtitle: Text([
          '${r['created_at']}'.length >= 16 ? '${r['created_at']}'.substring(0, 16).replaceAll('T', ' ') : '',
          if (r['by'] != null) '${r['by']}',
          if (r['notes'] != null) '${r['notes']}',
        ].where((e) => e.isNotEmpty).join(' · ')),
        trailing: Text(
          '${numOf(r['quantity']) > 0 ? '+' : ''}${numOf(r['quantity'])}',
          style: TextStyle(fontWeight: FontWeight.w700, color: numOf(r['quantity']) > 0 ? okGreen : badRed),
        ),
      ),
  ]);
}

/// The product form's fields, with the website options the desktop's Website tab has.
List<F> productFields([Map? i, List categories = const []]) => [
      F('name', 'Name'.tr, initial: i?['name'], required: true),
      F('sku', 'Code (SKU)'.tr, initial: i?['sku'], required: true),
      F('selling_price', 'Selling price'.tr, kind: K.money, initial: i?['selling_price']),
      F('purchase_price', 'Buying price'.tr, kind: K.money, initial: i?['purchase_price']),
      F('unit', 'Unit'.tr, initial: i?['unit'] ?? 'pcs'),
      F('gst_percent', 'GST %'.tr, kind: K.choice, initial: numOf(i?['gst_percent']).toInt(), choices: [
        for (final g in const [0, 5, 12, 18, 28]) ('$g%', g),
      ]),
      F('hsn_code', 'HSN code'.tr, initial: i?['hsn_code']),
      F('production_cost', 'Making cost'.tr, kind: K.money, initial: i?['production_cost']),
      if (categories.isNotEmpty)
        F('category_id', 'Category'.tr, kind: K.choice, initial: i?['category_id'], choices: [
          ('(none)'.tr, null),
          for (final c in categories.cast<Map>()) ('${c['name']}', c['id']),
        ]),
      F('min_stock', 'Warn me below'.tr, kind: K.number, initial: i?['min_stock'] ?? 5),
      if (i == null) F('current_stock', 'Starting stock'.tr, kind: K.number, initial: 0),
      // What the website (storefront) shows, as on the desktop's Website tab.
      F('is_published', 'Show this product on the website'.tr, kind: K.flag, initial: i?['is_published'] == true),
      F('slug', 'Web address'.tr, initial: i?['slug'], hint: 'made from the name if empty'.tr),
      F('description', 'Description'.tr, kind: K.multiline, initial: i?['description']),
      F('short_desc', 'Short line'.tr, initial: i?['short_desc'], hint: 'one line for the shop page'.tr),
      F('wood_type', 'Wood'.tr, initial: i?['wood_type'], hint: 'e.g. Teak'.tr),
      F('dim_l', 'Length (mm)'.tr, kind: K.number, initial: (i?['dimensions_mm'] as Map?)?['l']),
      F('dim_w', 'Width (mm)'.tr, kind: K.number, initial: (i?['dimensions_mm'] as Map?)?['w']),
      F('dim_h', 'Height (mm)'.tr, kind: K.number, initial: (i?['dimensions_mm'] as Map?)?['h']),
      F('made_to_order', 'Made to order'.tr, kind: K.flag, initial: i?['made_to_order'] == true),
      F('lead_time_days', 'Lead time (days)'.tr, kind: K.number, initial: i?['lead_time_days']),
      F('is_furniture', 'Furniture (shows in the 3D Lab)'.tr, kind: K.flag, initial: i?['is_furniture'] == true),
    ];

Map<String, Object?> productBody(Map<String, Object?> v) {
  final dims = {
    for (final k in ['l', 'w', 'h'])
      if (v['dim_$k'] is num && (v['dim_$k'] as num) > 0) k: (v['dim_$k'] as num).toInt(),
  };
  final days = v['lead_time_days'];
  return {
    for (final e in v.entries)
      if (!e.key.startsWith('dim_')) e.key: e.value,
    'dimensions_mm': dims.isEmpty ? null : dims,
    'lead_time_days': days is num && days > 0 ? days.toInt() : null,
      'selling_price': v['selling_price'] ?? 0,
      'purchase_price': v['purchase_price'] ?? 0,
      'production_cost': v['production_cost'] ?? 0,
      'gst_percent': v['gst_percent'] ?? 0,
      'unit': v['unit'] ?? 'pcs',
      if (v.containsKey('current_stock')) 'current_stock': v['current_stock'] ?? 0,
  };
}

/// Stock: every product with its price and quantity; owner/manager can add, edit, adjust.
class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  String _q = '';
  int _gen = 0;
  Map<String, dynamic> _held = {};

  bool get _canEdit => AppScope.of(context).session.can('items:item:write');

  Future<List> _categories() async {
    try {
      return (await AppScope.of(context).session.api.getJson('/categories/') as List?) ?? [];
    } catch (_) {
      return []; // no right to see them, or an older server: the form leaves the field out
    }
  }

  Future<void> _add() async {
    final cats = await _categories();
    if (!mounted) return;
    final v = await showForm(context, 'Add product'.tr, productFields(null, cats));
    if (v == null || !mounted) return;
    if (await guard(context, () async => AppScope.of(context).session.api.postJson('/items/', productBody(v)), done: 'Product added'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _edit(Map i) async {
    final cats = await _categories();
    if (!mounted) return;
    final v = await showForm(context, 'Edit product'.tr, productFields(i, cats));
    if (v == null || !mounted) return;
    if (await guard(context, () async => AppScope.of(context).session.api.putJson('/items/${i['id']}', productBody(v)), done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _adjust(Map i) async {
    final v = await showForm(
        context,
        'Adjust stock: {0}'.trf([i['name']]),
        [
          F('quantity', 'Change (+ adds, − removes)'.tr, kind: K.number, required: true, hint: 'e.g. 5 or -2'.tr),
          F('notes', 'Reason'.tr, hint: 'e.g. counted the shelf'.tr),
        ],
        ok: 'Apply'.tr);
    if (v == null || !mounted) return;
    if (await guard(
        context,
        () async => AppScope.of(context).session.api.patchJson(
            '/items/${i['id']}/stock', {'quantity': (v['quantity'] as num).toInt(), 'notes': v['notes'] ?? ''}),
        done: 'Stock updated'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _delete(Map i) async {
    if (!await confirm(context, 'Delete product'.tr, 'Delete "{0}"? This cannot be undone.'.trf([i['name']]), ok: 'Delete'.tr) ||
        !mounted) {
      return;
    }
    if (await guard(context, () async => AppScope.of(context).session.api.deleteJson('/items/${i['id']}'), done: 'Deleted'.tr)) {
      setState(() => _gen++);
    }
  }

  void _open(Map i) => actionSheet(context, '${i['name']}', [
        ('Stock history'.tr, () => showMovements(context, 'History: {0}'.trf([i['name']]), 'item_id', '${i['id']}')),
        if (_canEdit) ('Adjust stock'.tr, () => _adjust(i)),
        if (_canEdit) ('Edit product'.tr, () => _edit(i)),
        if (AppScope.of(context).session.can('assets:file:read')) ('Photos'.tr, () => pushScoped<void>(context, ProductPhotosPage(item: i))),
        if (_canEdit) ('Delete'.tr, () => _delete(i)),
      ]);

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Stock'.tr,
        fab: _canEdit ? addFab('Add product'.tr, _add) : null,
        body: Loader<List>(
          key: ValueKey(_gen),
          load: (api) async {
            final items = await api.allItems();
            try {
              _held = Map<String, dynamic>.from(await api.getJson('/items/held') as Map);
            } catch (_) {
              _held = {}; // an older server, or no right to see it
            }
            return items;
          },
          builder: (c, items, reload) {
            final q = _q.toLowerCase();
            final shown = items
                .where((i) => '${i['name']}'.toLowerCase().contains(q) || '${i['sku'] ?? ''}'.toLowerCase().contains(q))
                .toList();
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
              searchBox((v) => setState(() => _q = v), 'Search by name or code'.tr),
              gap(12),
              if (shown.isEmpty) hint('No products found.'.tr),
              for (final i in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: '${i['name']}',
                    lines: [
                      '${i['sku'] ?? ''} · ${rupees(i['selling_price'])}',
                      if (numOf(_held['${i['id']}']) > 0) '{0} held for orders: {1} can be sold'.trf([numOf(_held['${i['id']}']), numOf(i['current_stock']) - numOf(_held['${i['id']}'])]),
                    ],
                    onTap: () => _open(i),
                    trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text('${numOf(i['current_stock'])} ${i['unit'] ?? ''}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      numOf(i['current_stock']) <= 0
                          ? StatusChip('Out'.tr, badRed)
                          : numOf(i['current_stock']) <= numOf(i['min_stock'])
                              ? StatusChip('Low'.tr, brandGold)
                              : StatusChip('OK'.tr, okGreen),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}

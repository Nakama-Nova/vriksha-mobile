import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../lang.dart';
import 'people_extras.dart' show whereAmI;

String get notPlaced => 'Not placed yet'.tr;
List<(String, Object?)> get _placeKinds => <(String, Object?)>[('Plant unit'.tr, 'plant'), ('Shop'.tr, 'shop')];

/// The states the shop works in or will; any other can be typed.
const shopStates = ['Andhra Pradesh', 'Tamil Nadu', 'Karnataka'];

/// The state to save for a place: a typed one wins over the picked one; "" clears it.
String placeState(Map v) {
  final typed = '${v['other_state'] ?? ''}'.trim();
  return typed.isNotEmpty ? typed : '${v['state'] ?? ''}';
}

/// "2", "2.5", "0.25": no trailing zeros.
String qtyText(Object? v) => numOf(v).toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');

/// ('item'|'material', id): what a stock row is about.
(String, String) thingKey(Map r) => r['item_id'] != null ? ('item', '${r['item_id']}') : ('material', '${r['raw_material_id']}');

String placeName(List places, Object? id) {
  if (id == null || '$id'.isEmpty) return notPlaced;
  for (final p in places) {
    if ('${p['id']}' == '$id') return '${p['name']}';
  }
  return 'Unknown place'.tr;
}

/// Places: where the stock is. Pick a place (or "Not placed yet") to see what it holds, search,
/// and move stock from one place to another. Owner and manager move stock, sales staff can
/// look, and only the owner adds or changes a place (the plant units and the shop).
class PlacesScreen extends StatefulWidget {
  const PlacesScreen({super.key});
  @override
  State<PlacesScreen> createState() => _PlacesScreenState();
}

class _PlacesScreenState extends State<PlacesScreen> {
  int _view = 0; // 0 what is where, 1 recent moves, 2 the places
  String _where = 'all'; // 'all', 'none' or a place id
  String? _kind; // 'item' | 'material'
  String _search = '';
  int _gen = 0;
  List _places = [], _levels = [];

  Future<(List, List, List)> _load(ApiClient api) async {
    final places = await api.getJson('/plant-units/') as List;
    // stock at places, then the stock with no place yet, as one list
    final placed = await api.getJson('/stock/levels', {'limit': '500'}) as List;
    final unplaced = await api.getJson('/stock/unassigned', {'limit': '500'}) as List;
    final moves = await api.getJson('/stock/transfers', {'limit': '50'}) as List;
    return (places, [...placed, ...unplaced], moves);
  }

  Future<void> _move(Map? preset) async {
    if (!_levels.any((r) => numOf(r['quantity']) > 0)) return snack(context, 'There is no stock to move yet.'.tr);
    final body = await pushScoped<Map<String, Object?>>(context, MoveStockPage(places: _places, levels: _levels, preset: preset));
    if (body == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.postJson('/stock/transfers', body), done: 'Stock moved'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _savePlace([Map? p]) async {
    final state = '${p?['state'] ?? ''}';
    final v = await showForm(context, p == null ? 'Add place'.tr : 'Edit place'.tr, [
      F('name', 'Name'.tr, required: true, initial: p?['name'], hint: 'e.g. Carving unit'.tr),
      F('code', 'Code'.tr, required: true, initial: p?['code'], hint: 'Short code, e.g. U1'.tr),
      F('kind', 'Kind'.tr, kind: K.choice, choices: _placeKinds, initial: p?['kind'] ?? 'plant'),
      F('state', 'State (decides professional tax)'.tr, kind: K.choice, initial: state, choices: [
        ('Not set'.tr, ''),
        for (final s in {...shopStates, if (state.isNotEmpty) state}) (s.tr, s),
      ]),
      F('other_state', 'Another state, if not listed'.tr),
      F('has_till', 'Has a till (takes payment at the counter)'.tr, kind: K.flag, initial: p?['has_till'] == true),
      F('require_till', 'Refuse bills here until a till shift is open (needs a till)'.tr, kind: K.flag, initial: p?['require_till'] == true),
      F('latitude', 'Latitude'.tr, kind: K.number, initial: p?['latitude']),
      F('longitude', 'Longitude'.tr, kind: K.number, initial: p?['longitude']),
      F('radius_m', 'Attendance radius (m)'.tr, kind: K.number, initial: p?['radius_m'] ?? 100),
      F('is_active', 'In use'.tr, kind: K.flag, initial: p?['is_active'] ?? true),
    ]);
    if (v == null || !mounted) return;
    if ('${v['code']}'.length > 10) return snack(context, 'The code can be at most 10 characters.'.tr);
    if (placeState(v).length > 40) return snack(context, 'The state can be at most 40 characters.'.tr);
    final radius = numOf(v['radius_m']);
    if (radius < 1 || radius > 5000) return snack(context, 'The attendance radius must be between 1 and 5000 m.'.tr);
    final lat = numOf(v['latitude']), lng = numOf(v['longitude']);
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return snack(context, 'Check the latitude and longitude.'.tr);
    final body = {
      'name': v['name'],
      'code': v['code'],
      'kind': v['kind'],
      'state': placeState(v),
      'has_till': v['has_till'],
      'require_till': v['require_till'] == true && v['has_till'] == true, // off with the till, as on the desktop
      'latitude': lat,
      'longitude': lng,
      'radius_m': radius,
      'is_active': v['is_active'],
    };
    final api = AppScope.of(context).session.api;
    if (await guard(
        context,
        () async => p == null ? api.postJson('/plant-units/', body) : api.putJson('/plant-units/${p['id']}', body),
        done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final canMove = session.can('inventory:stock_location:transfer');
    final owner = session.can('plants:plant_unit:write');
    return Screen(
      title: 'Places'.tr,
      fab: owner ? addFab('Add place'.tr, _savePlace) : null,
      body: Loader<(List, List, List)>(
        key: ValueKey(_gen),
        load: _load,
        builder: (c, d, reload) {
          final (places, levels, moves) = d;
          _places = places;
          _levels = levels;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            hint('Each place keeps its own count; the total on a product or material does not change when you move it.'
                '{0}'.trf([canMove ? ' Tap a row to move it.'.tr : ''])),
            gap(10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(onPressed: () => whereAmI(context), child: Text('Where am I?'.tr)),
            ),
            gap(10),
            if (canMove)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: () => _move(null),
                  icon: const Icon(Icons.swap_horiz),
                  label: Text('Move stock'.tr),
                ),
              ),
            gap(10),
            SegmentedButton<int>(
              segments: [
                ButtonSegment(value: 0, label: Text('What is where'.tr)),
                ButtonSegment(value: 1, label: Text('Recent moves'.tr)),
                ButtonSegment(value: 2, label: Text('Places'.tr)),
              ],
              selected: {_view},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _view = s.first),
            ),
            gap(12),
            if (_view == 0) ..._stock(places, levels, canMove),
            if (_view == 1) ..._moves(places, levels, moves),
            if (_view == 2) ..._placesList(places, owner),
          ]);
        },
      ),
    );
  }

  List<Widget> _stock(List places, List levels, bool canMove) {
    final chips = <(String, String, int)>[
      ('all', 'Everywhere'.tr, levels.length),
      for (final p in places) ('${p['id']}', '${p['name']}', levels.where((r) => '${r['location_id']}' == '${p['id']}').length),
      ('none', notPlaced, levels.where((r) => r['location_id'] == null).length),
    ];
    final text = _search.toLowerCase();
    final rows = [
      for (final r in levels)
        if (!(_where == 'none' && r['location_id'] != null) &&
            !(_where != 'all' && _where != 'none' && '${r['location_id']}' != _where) &&
            (_kind == null || thingKey(r).$1 == _kind) &&
            (text.isEmpty || '${r['name']}'.toLowerCase().contains(text)))
          r
    ];
    return [
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final (id, label, n) in chips)
          ChoiceChip(label: Text('$label ($n)'), selected: _where == id, onSelected: (_) => setState(() => _where = id)),
      ]),
      gap(10),
      searchBox((v) => setState(() => _search = v.trim()), 'Search by name'.tr),
      gap(10),
      DropdownButtonFormField<String?>(
        initialValue: _kind,
        isExpanded: true,
        decoration: InputDecoration(labelText: 'Show'.tr),
        items: [
          DropdownMenuItem(value: null, child: Text('Products and materials'.tr)),
          DropdownMenuItem(value: 'item', child: Text('Products'.tr)),
          DropdownMenuItem(value: 'material', child: Text('Materials'.tr)),
        ],
        onChanged: (v) => setState(() => _kind = v),
      ),
      gap(12),
      if (rows.isEmpty) hint('Nothing here.'.tr),
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RowCard(
            title: '${r['name']}',
            lines: ['${thingKey(r).$1 == 'item' ? 'Product'.tr : 'Material'.tr} · ${r['location_name'] ?? notPlaced}'],
            trailing: Text(qtyText(r['quantity']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            onTap: canMove ? () => _move(r) : null,
          ),
        ),
    ];
  }

  List<Widget> _moves(List places, List levels, List moves) {
    final names = {for (final r in levels) thingKey(r): '${r['name']}'};
    if (moves.isEmpty) return [hint('No moves yet.'.tr)];
    return [
      for (final m in moves)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RowCard(
            title: names[m['item_id'] != null ? ('item', '${m['item_id']}') : ('material', '${m['raw_material_id']}')] ??
                (m['item_id'] != null ? 'Product'.tr : 'Material'.tr),
            lines: [
              showTime(m['created_at']),
              '${placeName(places, m['from_location_id'])} → ${placeName(places, m['to_location_id'])}',
              '${m['notes'] ?? ''}',
            ],
            trailing: Text(qtyText(m['quantity']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ),
    ];
  }

  List<Widget> _placesList(List places, bool owner) => [
        if (places.isEmpty) hint('No places yet.'.tr),
        for (final p in places)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: RowCard(
              title: '${p['code']} · ${p['name']}',
              lines: [
                '{0}{1} · radius {2} m'.trf([p['kind'] == 'shop' ? 'Shop'.tr : 'Plant unit'.tr, p['has_till'] == true ? ' · has a till'.tr : '', qtyText(p['radius_m'])]),
                p['is_active'] == false ? 'Switched off'.tr : 'In use'.tr,
              ],
              onTap: owner ? () => _savePlace(p) : null,
            ),
          ),
      ];
}

/// Move stock between places. Choose where from first; the list shows only what is there,
/// the amount is limited to it, and a line shows what each place will hold afterwards.
/// Pops with the body for POST /stock/transfers.
class MoveStockPage extends StatefulWidget {
  const MoveStockPage({super.key, required this.places, required this.levels, this.preset});
  final List places;
  final List levels;
  final Map? preset;
  @override
  State<MoveStockPage> createState() => _MoveStockPageState();
}

class _MoveStockPageState extends State<MoveStockPage> {
  late String _from; // a place id, or '' for "Not placed yet"
  int _thing = 0; // index into _here
  late String _to;
  final _qty = TextEditingController(text: '1');
  final _note = TextEditingController();
  String? _problem;

  String _loc(Object? id) => id == null ? '' : '$id';

  /// Only places that hold something can be moved from.
  List<String> get _origins => [
        for (final id in {for (final r in widget.levels) if (numOf(r['quantity']) > 0) _loc(r['location_id'])}) id
      ];

  List<Map> _here(String from) =>
      [for (final r in widget.levels) if (_loc(r['location_id']) == from && numOf(r['quantity']) > 0) r as Map];

  List<String> _destinations(String from) => [
        for (final id in ['', ...widget.places.where((p) => p['is_active'] != false).map((p) => '${p['id']}')])
          if (id != from) id
      ];

  @override
  void initState() {
    super.initState();
    final p = widget.preset;
    final origins = _origins;
    _from = p != null && origins.contains(_loc(p['location_id'])) ? _loc(p['location_id']) : origins.first;
    final here = _here(_from);
    if (p != null) {
      final i = here.indexWhere((r) => thingKey(r) == thingKey(p));
      if (i >= 0) _thing = i;
    }
    _to = _destinations(_from).first;
    _fit();
  }

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Map? get _row {
    final here = _here(_from);
    return _thing < here.length ? here[_thing] : null;
  }

  bool get _isMaterial => _row != null && thingKey(_row!).$1 == 'material';

  /// Start from 1 (or what is there, if less), as the desktop does.
  void _fit() {
    final avail = _row == null ? 0 : numOf(_row!['quantity']);
    _qty.text = qtyText(avail < 1 ? avail : 1);
  }

  double _after(String id, double delta) {
    final key = _row == null ? null : thingKey(_row!);
    final now = widget.levels
        .where((r) => _loc(r['location_id']) == id && thingKey(r as Map) == key)
        .fold<double>(0, (a, r) => a + numOf(r['quantity']).toDouble());
    return now + delta;
  }

  void _submit() {
    final row = _row;
    final qty = double.tryParse(_qty.text.trim()) ?? 0;
    final avail = row == null ? 0 : numOf(row['quantity']).toDouble();
    String? problem;
    if (row == null) {
      problem = 'Nothing to move.'.tr;
    } else if (qty <= 0) {
      problem = 'Enter how many to move.'.tr;
    } else if (qty > avail) {
      problem = 'Only {0} here.'.trf([qtyText(avail)]);
    } else if (!_isMaterial && qty != qty.roundToDouble()) {
      problem = 'Products move in whole numbers.'.tr;
    }
    if (problem != null) return setState(() => _problem = problem);
    final (kind, id) = thingKey(row!);
    Navigator.of(context).pop(<String, Object?>{
      'item_id': kind == 'item' ? id : null,
      'raw_material_id': kind == 'material' ? id : null,
      'from_location_id': _from.isEmpty ? null : _from,
      'to_location_id': _to.isEmpty ? null : _to,
      'quantity': qtyText(qty),
      'notes': _note.text.trim().isEmpty ? null : _note.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final here = _here(_from);
    final dests = _destinations(_from);
    final qty = double.tryParse(_qty.text.trim()) ?? 0;
    final row = _row;
    return Screen(
      title: 'Move stock'.tr,
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          initialValue: _from,
          isExpanded: true,
          decoration: InputDecoration(labelText: 'Move from'.tr),
          items: [for (final id in _origins) DropdownMenuItem(value: id, child: Text(placeName(widget.places, id)))],
          onChanged: (v) => setState(() {
            _from = v ?? _from;
            _thing = 0;
            _to = _destinations(_from).first;
            _fit();
          }),
        ),
        gap(10),
        DropdownButtonFormField<int>(
          key: ValueKey(_from), // a new list of things for each place
          initialValue: _thing < here.length ? _thing : 0,
          isExpanded: true,
          decoration: InputDecoration(labelText: 'What'.tr),
          items: [
            for (final (i, r) in here.indexed)
              DropdownMenuItem(value: i, child: Text('{0}  ·  {1} here'.trf([r['name'], qtyText(r['quantity'])]), overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            _thing = v ?? 0;
            _fit();
          }),
        ),
        gap(10),
        DropdownButtonFormField<String>(
          key: ValueKey('to$_from'),
          initialValue: dests.contains(_to) ? _to : dests.first,
          isExpanded: true,
          decoration: InputDecoration(labelText: 'Move to'.tr),
          items: [for (final id in dests) DropdownMenuItem(value: id, child: Text(placeName(widget.places, id)))],
          onChanged: (v) => setState(() => _to = v ?? _to),
        ),
        gap(10),
        TextField(
          controller: _qty,
          keyboardType: TextInputType.numberWithOptions(decimal: _isMaterial),
          decoration: InputDecoration(labelText: 'How many'.tr, helperText: row == null ? null : 'Up to {0}'.trf([qtyText(row['quantity'])])),
          onChanged: (_) => setState(() => _problem = null),
        ),
        gap(10),
        TextField(controller: _note, decoration: InputDecoration(labelText: 'Note'.tr, hintText: 'Optional, e.g. for the weekend sale'.tr)),
        gap(12),
        if (row != null && qty > 0)
          Text(
            'After the move:  {0} {1} → {2}'
            '   ·   {3} {4} → {5}'.trf([placeName(widget.places, _from), qtyText(_after(_from, 0)), qtyText(_after(_from, -qty)), placeName(widget.places, _to), qtyText(_after(_to, 0)), qtyText(_after(_to, qty))]),
            style: const TextStyle(color: textMuted),
          ),
        if (_problem != null) ...[gap(10), Text(_problem!, style: const TextStyle(color: badRed))],
        gap(16),
        FilledButton(onPressed: _submit, child: Text('Move'.tr)),
      ]),
    );
  }
}

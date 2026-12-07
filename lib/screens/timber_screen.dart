import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'places_screen.dart' show placeName, qtyText;

const _receive = 'timber:lot:receive';
const _move = 'timber:lot:move';
const _issue = 'timber:lot:issue';
const _master = 'timber:master:write';

// the desktop's lists, in its words
const _seasonings = <(String, Object?)>[('Green', 'green'), ('Air dried', 'air_dried'), ('Kiln dried', 'kiln_dried')];
const _statusFilter = [('In stock', 'in_stock'), ('Everything', 'all'), ('Used up', 'used_up'), ('Written off', 'written_off')];
const _statusWords = {'in_stock': 'In stock', 'used_up': 'Used up', 'written_off': 'Written off'};

String seasoningWord(Object? state) {
  for (final s in _seasonings) {
    if (s.$2 == state) return s.$1;
  }
  return '${state ?? ''}';
}

// The volume rules, copied from the backend so the receive form shows the cubic feet as you
// type. The server works out the figure that is kept; this one only previews it.

/// A measure to two places; 0 while it is missing.
double _measure(Object? v) {
  final n = numOf(v);
  return n > 0 ? double.parse(n.toStringAsFixed(2)) : 0;
}

/// Cubic feet of a lot: sawn is width x thickness x length / 144, a log goes by the
/// quarter girth. 0 while the form is half filled.
double lotCft(Map v) {
  final length = _measure(v['length_ft']);
  final quarter = _measure(v['girth_in']) / 4;
  final section = v['form'] == 'log' ? quarter * quarter : _measure(v['width_in']) * _measure(v['thickness_in']);
  return double.parse((section * length / 144 * numOf(v['pieces'])).toStringAsFixed(3));
}

double toM3(Object? cft) => numOf(cft) / 35.3147;

String volumeText(Map v) {
  final cft = lotCft(v);
  return cft > 0 ? 'Volume: ${cft.toStringAsFixed(3)} cft  (${toM3(cft).toStringAsFixed(3)} m³)' : 'Volume: fill in the measurements';
}

/// "10 ft x 12 in x 2 in" for sawn timber, "10 ft, girth 48 in" for a log.
String sizeText(Map lot) => lot['form'] == 'log'
    ? '${qtyText(lot['length_ft'])} ft, girth ${qtyText(lot['girth_in'])} in'
    : '${qtyText(lot['length_ft'])} ft x ${qtyText(lot['width_in'])} in x ${qtyText(lot['thickness_in'])} in';

/// Turn the receive form's answers into what the server takes (in place), or say what is wrong.
String? tidyReceive(Map<String, Object?> v) {
  if (v['species_id'] == null || v['place_id'] == null) {
    return 'Pick the species and the yard. Add species with “Species and grades”.';
  }
  final pieces = numOf(v['pieces']);
  if (pieces < 1 || pieces > 100000 || pieces != pieces.truncate()) return 'Pieces is a whole number.';
  if (lotCft(v) <= 0) return 'Fill in the measurements so the volume can be worked out.';
  for (final k in ['length_ft', 'width_in', 'thickness_in', 'girth_in', 'cost_total']) {
    final n = _measure(v[k]);
    v[k] = n > 0 ? n.toStringAsFixed(2) : null;
  }
  if (v['form'] == 'log') {
    v['width_in'] = v['thickness_in'] = null;
  } else {
    v['girth_in'] = null;
  }
  v['pieces'] = pieces.toInt();
  return null;
}

/// A number of pieces under [key] and the reason (issue, write off, count).
String? tidyPieces(Map<String, Object?> v, String key, int min, int max) {
  final n = numOf(v[key]);
  if (v[key] == null || n != n.truncate() || n < min || n > max) return 'Pieces: a whole number from $min to $max.';
  v[key] = n.toInt();
  return '${v['note'] ?? ''}'.length < 3 ? 'Say which job it is for, or why.' : null;
}

/// "Write off", "Move to Shed".
String movementWord(Map m, List places) {
  final words = '${m['kind']}'.split('_').join(' ');
  final what = words.isEmpty ? '' : words[0].toUpperCase() + words.substring(1);
  return m['kind'] == 'move' && m['to_place_id'] != null ? '$what to ${placeName(places, m['to_place_id'])}' : what;
}

String _signed(num n, [int dp = 0]) => '${n < 0 ? '' : '+'}${n.toStringAsFixed(dp)}';

String _nameOf(List<Map> rows, Object? id) {
  for (final r in rows) {
    if (r['id'] == id) return '${r['name']}';
  }
  return '';
}

List<(String, Object?)> _named(Iterable<Map> rows) => [for (final r in rows) ('${r['name']}', r['id'])];

List<Map> _live(List<Map> rows) => [for (final r in rows) if (r['is_active'] != false) r];

class _Data {
  _Data(this.places, this.species, this.grades, this.lots, this.summary);
  final List<Map> places, species, grades, lots, summary;
}

/// What is in the yards now, by species.
String summaryText(List<Map> rows) {
  if (rows.isEmpty) return 'Nothing in the yards yet. Receive a lot to start.';
  final cft = <String, num>{};
  for (final r in rows) {
    cft['${r['species']}'] = (cft['${r['species']}'] ?? 0) + numOf(r['cft']);
  }
  final parts = [
    for (final name in cft.keys.toList()..sort()) '$name ${cft[name]!.toStringAsFixed(1)} cft (${toM3(cft[name]).toStringAsFixed(2)} m³)',
  ];
  return 'In the yards now: ${parts.join(',  ')}';
}

/// The server's stock list printout: what the filters on screen show, every lot of it.
String stockPdfPath(String status, {String? yard, String? species, String? seasoning, String code = ''}) => Uri(
        path: '/timber/lots.pdf',
        queryParameters: {'status': status, 'place_id': ?yard, 'species_id': ?species, 'seasoning': ?seasoning, if (code.isNotEmpty) 'q': code})
    .toString();

/// The timber yard: every lot of logs and sawn timber with its size, cubic feet, bay,
/// seasoning and papers. A depot manager sees only their own yard (the server filters, and
/// the actions follow what each yard allows). The desktop's Timber screen.
class TimberScreen extends StatefulWidget {
  const TimberScreen({super.key});
  @override
  State<TimberScreen> createState() => _TimberScreenState();
}

class _TimberScreenState extends State<TimberScreen> {
  String? _yard, _species, _season;
  String _status = 'in_stock';
  String _code = '';
  int _gen = 0;

  Future<_Data> _load(ApiClient api) async {
    Future<List<Map>> list(String path, [Map<String, String>? query]) async =>
        ((await api.getJson(path, query)) as List).cast<Map>();
    return _Data(
      _live(await list('/plant-units/')),
      await list('/timber/species'),
      await list('/timber/grades'),
      await list('/timber/lots', {
        'status': _status,
        'limit': '200',
        'place_id': ?_yard,
        'species_id': ?_species,
        'seasoning': ?_season,
        if (_code.isNotEmpty) 'q': _code,
      }),
      await list('/timber/summary'),
    );
  }

  Future<void> _post(String path, Map body, String done) async {
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => await api.postJson(path, body), done: done) && mounted) setState(() => _gen++);
  }

  Future<void> _book() async {
    final s = AppScope.of(context).session;
    final api = s.api;
    var species = <Map>[], grades = <Map>[], places = <Map>[];
    if (!await guard(context, () async {
          species = _live(((await api.getJson('/timber/species')) as List).cast<Map>());
          grades = _live(((await api.getJson('/timber/grades')) as List).cast<Map>());
          places = [for (final p in _live(((await api.getJson('/plant-units/')) as List).cast<Map>())) if (s.can(_receive, p['id'])) p];
        }) ||
        !mounted) {
      return;
    }
    final v = await showForm(context, 'Receive a lot', [
      _choice('species_id', 'Species', _named(species)),
      _choice('grade_id', 'Grade', [('(no grade)', null), ..._named(grades)]),
      _choice('form', 'Kind', const [('Sawn pieces (planks, scantlings)', 'sawn'), ('Logs', 'log')]),
      const F('length_ft', 'Length, feet', kind: K.number),
      const F('width_in', 'Width, inches (sawn)', kind: K.number),
      const F('thickness_in', 'Thickness, inches (sawn)', kind: K.number),
      const F('girth_in', 'Girth, inches (log)', kind: K.number),
      const F('pieces', 'Pieces', kind: K.number, initial: 1, required: true),
      _choice('place_id', 'Yard', _named(places)),
      const F('bay', 'Bay', hint: 'Stack or rack, e.g. Stack 3'),
      _choice('seasoning', 'Seasoning', _seasonings),
      const F('permit_no', 'Permit no.', hint: 'Transit permit or supplier invoice number'),
      const F('permit_expiry', 'Papers expire on', kind: K.optDate),
      const F('cost_total', 'What the lot cost', kind: K.money),
      const F('notes', 'Notes'),
    ], ok: 'Receive', preview: volumeText, check: tidyReceive);
    if (v == null || !mounted) return;
    Map? lot;
    if (await guard(context, () async => lot = await api.postJson('/timber/lots', v) as Map) && mounted) {
      snack(context, 'Booked in as ${lot!['lot_code']}');
      setState(() => _gen++);
    }
  }

  Future<void> _ledger(_Data d, Map lot) async {
    final api = AppScope.of(context).session.api;
    Map? full;
    if (!await guard(context, () async => full = await api.getJson('/timber/lots/${lot['id']}') as Map) || !mounted) return;
    final l = full!;
    await infoSheet(context, '${l['lot_code']}: ledger', [
      Text('${sizeText(l)}, received ${l['received_pieces']} piece(s), ${l['received_cft']} cft. '
          'Now ${l['pieces']} piece(s), ${l['cft']} cft.'),
      gap(),
      OutlinedButton(
          onPressed: () => openPdf(context, '/timber/lots/${l['id']}/ledger.pdf', '${l['lot_code']}-ledger'), child: const Text('Print')),
      gap(),
      for (final m in (l['movements'] as List? ?? const []).cast<Map>())
        _spaced(RowCard(title: movementWord(m, d.places), lines: [
          '${showDate(m['created_at'])} ${showTime(m['created_at'])}',
          '${_signed(numOf(m['pieces_delta']))} piece(s), ${_signed(numOf(m['cft_delta']), 3)} cft',
          '${m['note'] ?? ''}',
        ])),
    ]);
  }

  Future<void> _moveLot(_Data d, Map lot) async {
    final s = AppScope.of(context).session;
    final v = await showForm(context, 'Move ${lot['lot_code']}', [
      _choice('place_id', 'Yard', _named(d.places.where((p) => s.can(_move, p['id']))), lot['place_id']),
      F('bay', 'Bay', initial: lot['bay'], hint: 'Stack or rack'),
    ], ok: 'Move');
    if (v != null && mounted) await _post('/timber/lots/${lot['id']}/move', v, 'Moved');
  }

  Future<void> _dry(Map lot) async {
    final v = await showForm(context, 'Seasoning of ${lot['lot_code']}', [_choice('state', 'Now', _seasonings, lot['seasoning'])]);
    if (v != null && mounted) await _post('/timber/lots/${lot['id']}/seasoning', v, 'Saved');
  }

  /// Issue to a job, write off waste, or set the pieces after a stock count.
  Future<void> _pieces(Map lot, String action, String title) async {
    final count = action == 'adjust';
    final key = count ? 'counted_pieces' : 'pieces';
    final have = numOf(lot['pieces']).toInt();
    final v = await showForm(
        context,
        '$title: ${lot['lot_code']}',
        [
          F(key, count ? 'Pieces counted' : 'Pieces', kind: K.number, initial: count ? have : 1, required: true),
          const F('note', 'Note', hint: 'Which job, or why (at least 3 letters)'),
        ],
        ok: title,
        preview: (_) => '$have piece(s) in the book, ${lot['cft']} cft',
        check: (v) => tidyPieces(v, key, count ? 0 : 1, count ? 100000 : have));
    if (v != null && mounted) await _post('/timber/lots/${lot['id']}/$action', v, count ? 'Count saved' : 'Saved');
  }

  void _actions(_Data d, Map lot) {
    final s = AppScope.of(context).session;
    final live = lot['status'] == 'in_stock';
    actionSheet(context, '${lot['lot_code']}', [
      ('Ledger: everything that happened to this lot', () => _ledger(d, lot)),
      if (live && s.can(_move, lot['place_id'])) ...[
        ('Move to another bay or yard', () => _moveLot(d, lot)),
        ('Dry: change the seasoning', () => _dry(lot)),
      ],
      if (live && s.can(_issue, lot['place_id'])) ...[
        ('Issue pieces to a job', () => _pieces(lot, 'issue', 'Issue')),
        ('Write off: lost, rotted or cut to waste', () => _pieces(lot, 'write-off', 'Write off')),
        ('Count: set the pieces after a stock count', () => _pieces(lot, 'adjust', 'Count')),
      ],
    ]);
  }

  Widget _lot(_Data d, Map lot) {
    final grade = _nameOf(d.grades, lot['grade_id']);
    final expired = lot['permit_expired'] == true;
    final bay = '${lot['bay'] ?? ''}';
    return _spaced(RowCard(
      title: '${lot['lot_code']}  ·  ${_nameOf(d.species, lot['species_id'])}${grade.isEmpty ? '' : ' · $grade'}',
      lines: [
        sizeText(lot),
        '${lot['pieces']} piece(s) · ${numOf(lot['cft']).toStringAsFixed(3)} cft (${numOf(lot['m3']).toStringAsFixed(2)} m³)',
        '${placeName(d.places, lot['place_id'])}${bay.isEmpty ? '' : ', $bay'} · ${seasoningWord(lot['seasoning'])}'
            '${lot['status'] == 'in_stock' ? '' : ' · ${_statusWords[lot['status']] ?? lot['status']}'}',
        if (lot['permit_no'] != null) 'Papers: ${lot['permit_no']}',
      ],
      trailing: expired
          ? const Text('Papers expired', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: badRed))
          : null,
      onTap: () => _actions(d, lot),
    ));
  }

  Widget _filter(String all, String? value, List<Map> rows, ValueChanged<String?> pick) => DropdownButtonFormField<String?>(
        initialValue: rows.any((r) => r['id'] == value) ? value : null,
        isExpanded: true,
        items: [
          DropdownMenuItem(value: null, child: Text(all)),
          for (final r in rows) DropdownMenuItem(value: '${r['id']}', child: Text('${r['name']}', overflow: TextOverflow.ellipsis)),
        ],
        onChanged: pick,
      );

  List<Widget> _filters(_Data d) => [
        Row(children: [
          Expanded(child: _filter('All yards', _yard, d.places, (v) => setState(() => _yard = v))),
          const SizedBox(width: 10),
          Expanded(child: _filter('All species', _species, d.species, (v) => setState(() => _species = v))),
        ]),
        gap(),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String?>(
              initialValue: _season,
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: null, child: Text('Any seasoning')),
                for (final s in _seasonings) DropdownMenuItem(value: '${s.$2}', child: Text(s.$1)),
              ],
              onChanged: (v) => setState(() => _season = v),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _status,
              isExpanded: true,
              items: [for (final s in _statusFilter) DropdownMenuItem(value: s.$2, child: Text(s.$1))],
              onChanged: (v) => setState(() => _status = v ?? 'in_stock'),
            ),
          ),
        ]),
        gap(),
        TextFormField(
          initialValue: _code,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(labelText: 'Lot code', prefixIcon: Icon(Icons.search)),
          onFieldSubmitted: (v) => setState(() => _code = v.trim()),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    return Screen(
      title: 'Timber yard',
      fab: s.can(_receive) ? addFab('Receive a lot', _book) : null,
      body: Loader<_Data>(
        key: ValueKey('$_gen|$_yard|$_species|$_season|$_status|$_code'),
        load: _load,
        builder: (c, d, reload) {
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            hint(summaryText(d.summary)),
            gap(),
            Wrap(spacing: 8, children: [
              OutlinedButton(
                onPressed: () => openPdf(
                    c, stockPdfPath(_status, yard: _yard, species: _species, seasoning: _season, code: _code), 'timber-stock'),
                child: const Text('Print stock'),
              ),
              if (s.can(_master))
                OutlinedButton(
                  onPressed: () async {
                    await pushScoped(context, const TimberMastersScreen());
                    if (mounted) setState(() => _gen++);
                  },
                  child: const Text('Species and grades'),
                ),
            ]),
            gap(),
            ..._filters(d),
            gap(),
            if (d.lots.isEmpty) hint('No lots match.'),
            for (final lot in d.lots) _lot(d, lot),
          ]);
        },
      ),
    );
  }
}

F _choice(String key, String label, List<(String, Object?)> choices, [Object? now]) => F(key, label,
    kind: K.choice,
    choices: choices,
    initial: choices.any((c) => c.$2 == now) ? now : (choices.isEmpty ? null : choices.first.$2));

Widget _spaced(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 8), child: child);

/// Species and grades: add new ones. Existing ones keep their names (lots point at them).
class TimberMastersScreen extends StatefulWidget {
  const TimberMastersScreen({super.key});
  @override
  State<TimberMastersScreen> createState() => _TimberMastersScreenState();
}

class _TimberMastersScreenState extends State<TimberMastersScreen> {
  Future<void> _add(String path, String title, List<F> fields, Future<void> Function() reload,
      [Map<String, Object?> more = const {}]) async {
    final v = await showForm(context, title, fields, ok: 'Add');
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => await api.postJson(path, {...v, ...more}), done: 'Added') && mounted) await reload();
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Species and grades',
        body: Loader<(List<Map>, List<Map>)>(
          load: (api) async => (
            ((await api.getJson('/timber/species')) as List).cast<Map>(),
            ((await api.getJson('/timber/grades')) as List).cast<Map>(),
          ),
          builder: (c, d, reload) {
            final (species, grades) = d;
            return ListView(padding: const EdgeInsets.all(16), children: [
              heading('Species'),
              for (final x in species) _spaced(RowCard(title: '${x['name']}', lines: ['${x['local_name'] ?? ''}'])),
              OutlinedButton(
                onPressed: () => _add('/timber/species', 'Add species',
                    const [F('name', 'Name', required: true), F('local_name', 'Local name (optional)')], reload),
                child: const Text('Add species'),
              ),
              heading('Grades'),
              for (final x in grades) _spaced(RowCard(title: '${x['name']}')),
              OutlinedButton(
                onPressed: () => _add('/timber/grades', 'Add grade', const [F('name', 'Grade, e.g. Premium, A, B', required: true)],
                    reload, {'sort_order': grades.length + 1}),
                child: const Text('Add grade'),
              ),
            ]);
          },
        ),
      );
}

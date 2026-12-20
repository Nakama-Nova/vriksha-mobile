import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'places_screen.dart' show placeName, qtyText;
import '../lang.dart';

const _receive = 'timber:lot:receive';
const _move = 'timber:lot:move';
const _issue = 'timber:lot:issue';
const _master = 'timber:master:write';

// the desktop's lists, in its words
List<(String, Object?)> get _seasonings => <(String, Object?)>[('Green'.tr, 'green'), ('Air dried'.tr, 'air_dried'), ('Kiln dried'.tr, 'kiln_dried')];
List<(String, String)> get _statusFilter => [('In stock'.tr, 'in_stock'), ('Everything'.tr, 'all'), ('Used up'.tr, 'used_up'), ('Written off'.tr, 'written_off')];
Map<String, String> get _statusWords => {'in_stock': 'In stock'.tr, 'used_up': 'Used up'.tr, 'written_off': 'Written off'.tr};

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
  return cft > 0 ? 'Volume: {0} cft  ({1} m³)'.trf([cft.toStringAsFixed(3), toM3(cft).toStringAsFixed(3)]) : 'Volume: fill in the measurements'.tr;
}

/// "10 ft x 12 in x 2 in" for sawn timber, "10 ft, girth 48 in" for a log.
String sizeText(Map lot) => lot['form'] == 'log'
    ? '{0} ft, girth {1} in'.trf([qtyText(lot['length_ft']), qtyText(lot['girth_in'])])
    : '{0} ft x {1} in x {2} in'.trf([qtyText(lot['length_ft']), qtyText(lot['width_in']), qtyText(lot['thickness_in'])]);

/// Turn the receive form's answers into what the server takes (in place), or say what is wrong.
String? tidyReceive(Map<String, Object?> v) {
  if (v['species_id'] == null || v['place_id'] == null) {
    return 'Pick the species and the yard. Add species with “Species and grades”.'.tr;
  }
  final pieces = numOf(v['pieces']);
  if (pieces < 1 || pieces > 100000 || pieces != pieces.truncate()) return 'Pieces is a whole number.'.tr;
  if (lotCft(v) <= 0) return 'Fill in the measurements so the volume can be worked out.'.tr;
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
  if (v[key] == null || n != n.truncate() || n < min || n > max) return 'Pieces: a whole number from {0} to {1}.'.trf([min, max]);
  v[key] = n.toInt();
  return '${v['note'] ?? ''}'.length < 3 ? 'Say which job it is for, or why.'.tr : null;
}

/// "Write off", "Move to Shed".
String movementWord(Map m, List places) {
  final words = '${m['kind']}'.split('_').join(' ');
  final what = words.isEmpty ? '' : words[0].toUpperCase() + words.substring(1);
  return m['kind'] == 'move' && m['to_place_id'] != null ? '{0} to {1}'.trf([what, placeName(places, m['to_place_id'])]) : what;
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
  _Data(this.places, this.species, this.grades, this.lots, this.summary, [this.yieldSummary]);
  final List<Map> places, species, grades, lots, summary;
  final Map? yieldSummary;
}

/// What is in the yards now, by species.
String summaryText(List<Map> rows) {
  if (rows.isEmpty) return 'Nothing in the yards yet. Receive a lot to start.'.tr;
  final cft = <String, num>{};
  for (final r in rows) {
    cft['${r['species']}'] = (cft['${r['species']}'] ?? 0) + numOf(r['cft']);
  }
  final parts = [
    for (final name in cft.keys.toList()..sort()) '{0} {1} cft ({2} m³)'.trf([name, cft[name]!.toStringAsFixed(1), toM3(cft[name]).toStringAsFixed(2)]),
  ];
  return 'In the yards now: {0}'.trf([parts.join(',  ')]);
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
    Map? ysum;
    try {
      ysum = (await api.getJson('/timber/yield-summary')) as Map?;
    } catch (_) {}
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
      ysum,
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
    final v = await showForm(context, 'Receive a lot'.tr, [
      _choice('species_id', 'Species'.tr, _named(species)),
      _choice('grade_id', 'Grade'.tr, [('(no grade)'.tr, null), ..._named(grades)]),
      _choice('form', 'Kind'.tr, [('Sawn pieces (planks, scantlings)'.tr, 'sawn'), ('Logs'.tr, 'log')]),
      F('length_ft', 'Length, feet'.tr, kind: K.number),
      F('width_in', 'Width, inches (sawn)'.tr, kind: K.number),
      F('thickness_in', 'Thickness, inches (sawn)'.tr, kind: K.number),
      F('girth_in', 'Girth, inches (log)'.tr, kind: K.number),
      F('pieces', 'Pieces'.tr, kind: K.number, initial: 1, required: true),
      _choice('place_id', 'Yard'.tr, _named(places)),
      F('bay', 'Bay'.tr, hint: 'Stack or rack, e.g. Stack 3'.tr),
      _choice('seasoning', 'Seasoning'.tr, _seasonings),
      F('permit_no', 'Permit no.'.tr, hint: 'Transit permit or supplier invoice number'.tr),
      F('permit_expiry', 'Papers expire on'.tr, kind: K.optDate),
      F('cost_total', 'What the lot cost'.tr, kind: K.money),
      F('notes', 'Notes'.tr),
    ], ok: 'Receive'.tr, preview: volumeText, check: tidyReceive);
    if (v == null || !mounted) return;
    Map? lot;
    if (await guard(context, () async => lot = await api.postJson('/timber/lots', v) as Map) && mounted) {
      snack(context, 'Booked in as {0}'.trf([lot!['lot_code']]));
      setState(() => _gen++);
    }
  }

  Future<void> _ledger(_Data d, Map lot) async {
    final api = AppScope.of(context).session.api;
    Map? full;
    if (!await guard(context, () async => full = await api.getJson('/timber/lots/${lot['id']}') as Map) || !mounted) return;
    final l = full!;
    await infoSheet(context, '{0}: ledger'.trf([l['lot_code']]), [
      Text('{0}, received {1} piece(s), {2} cft. '
          'Now {3} piece(s), {4} cft.'.trf([sizeText(l), l['received_pieces'], l['received_cft'], l['pieces'], l['cft']])),
      gap(),
      OutlinedButton(
          onPressed: () => openPdf(context, '/timber/lots/${l['id']}/ledger.pdf', '${l['lot_code']}-ledger'), child: Text('Print'.tr)),
      gap(),
      for (final m in (l['movements'] as List? ?? const []).cast<Map>())
        _spaced(RowCard(title: movementWord(m, d.places), lines: [
          '${showDate(m['created_at'])} ${showTime(m['created_at'])}',
          '{0} piece(s), {1} cft'.trf([_signed(numOf(m['pieces_delta'])), _signed(numOf(m['cft_delta']), 3)]),
          '${m['note'] ?? ''}',
        ])),
    ]);
  }

  Future<void> _moveLot(_Data d, Map lot) async {
    final s = AppScope.of(context).session;
    final v = await showForm(context, 'Move {0}'.trf([lot['lot_code']]), [
      _choice('place_id', 'Yard'.tr, _named(d.places.where((p) => s.can(_move, p['id']))), lot['place_id']),
      F('bay', 'Bay'.tr, initial: lot['bay'], hint: 'Stack or rack'.tr),
    ], ok: 'Move'.tr);
    if (v != null && mounted) await _post('/timber/lots/${lot['id']}/move', v, 'Moved'.tr);
  }

  Future<void> _dry(Map lot) async {
    final v = await showForm(context, 'Seasoning of {0}'.trf([lot['lot_code']]), [_choice('state', 'Now'.tr, _seasonings, lot['seasoning'])]);
    if (v != null && mounted) await _post('/timber/lots/${lot['id']}/seasoning', v, 'Saved'.tr);
  }

  /// Issue to a job, write off waste, or set the pieces after a stock count.
  Future<void> _pieces(Map lot, String action, String title) async {
    final count = action == 'adjust';
    var jobs = <Map>[];
    if (action == 'issue') {
      // an older server has no list of open jobs: issue with a note, as before
      try {
        jobs = ((await AppScope.of(context).session.api.getJson('/timber/open-jobs') as List?) ?? []).cast<Map>();
      } catch (_) {}
      if (!mounted) return;
    }
    final key = count ? 'counted_pieces' : 'pieces';
    final have = numOf(lot['pieces']).toInt();
    final v = await showForm(
        context,
        '$title: ${lot['lot_code']}',
        [
          F(key, count ? 'Pieces counted'.tr : 'Pieces'.tr, kind: K.number, initial: count ? have : 1, required: true),
          if (jobs.isNotEmpty)
            F('job_id', 'For job'.tr, kind: K.choice, choices: [
              ('(none: say why in the note)'.tr, null),
              for (final j in jobs) ('${j['job_number']} ${j['what'] ?? ''}'.trim(), j['id']),
            ]),
          F('note', 'Note'.tr, hint: 'Which job, or why (at least 3 letters)'.tr),
        ],
        ok: title,
        preview: (_) => '{0} piece(s) in the book, {1} cft'.trf([have, lot['cft']]),
        check: (v) => v['job_id'] != null && '${v['note'] ?? ''}'.isEmpty
            ? tidyPieces({...v, 'note': 'for a job'}, key, count ? 0 : 1, count ? 100000 : have)
            : tidyPieces(v, key, count ? 0 : 1, count ? 100000 : have));
    if (v != null && mounted) await _post('/timber/lots/${lot['id']}/$action', v, count ? 'Count saved'.tr : 'Saved'.tr);
  }

  /// Saw some logs: the sizes that came out, each of which becomes its own lot. Waste is worked out by the server.
  Future<void> _saw(Map lot) async {
    final have = numOf(lot['pieces']).toInt();
    final head = await showForm(context, 'Saw logs: {0}'.trf([lot['lot_code']]), [
      F('pieces', 'Logs to saw'.tr, kind: K.number, required: true, initial: have),
      F('note', 'Note (optional)'.tr),
    ], ok: 'Next'.tr, about: 'Each size becomes its own lot. Sawing cannot be undone.'.tr,
        check: (v) => numOf(v['pieces']) < 1 || numOf(v['pieces']) > have ? 'Between 1 and {0}.'.trf([have]) : null);
    if (head == null || !mounted) return;
    final sizes = <Map<String, Object?>>[];
    Object? length = lot['length_ft'];
    while (sizes.length < 20) {
      final v = await showForm(context, 'Size {0}'.trf([sizes.length + 1]), [
        F('pieces', 'Pieces'.tr, kind: K.number, required: true),
        F('length_ft', 'Length, feet'.tr, kind: K.number, required: true, initial: length),
        F('width_in', 'Width, inches'.tr, kind: K.number, required: true),
        F('thickness_in', 'Thickness, inches'.tr, kind: K.number, required: true),
      ], ok: 'Add'.tr, about: sizes.isEmpty ? null : '{0} size(s) so far.'.trf([sizes.length]));
      if (v == null || !mounted) return;
      length = v['length_ft'];
      sizes.add({
        'pieces': numOf(v['pieces']).toInt(),
        'length_ft': numOf(v['length_ft']).toString(),
        'width_in': numOf(v['width_in']).toString(),
        'thickness_in': numOf(v['thickness_in']).toString(),
      });
      if (!await confirm(context, 'Another size?'.tr, '{0} size(s) so far.'.trf([sizes.length]), ok: 'Another size'.tr) || !mounted) break;
    }
    final api = AppScope.of(context).session.api;
    Map made = {};
    if (await guard(context, () async => made = await api.postJson('/timber/lots/${lot['id']}/convert',
            {'pieces': numOf(head['pieces']).toInt(), 'outputs': sizes, 'note': head['note']}) as Map) &&
        mounted) {
      snack(context, 'Sawn into {0}; waste {1} cft'.trf([[for (final l in (made['lots'] as List? ?? const [])) '${l['lot_code']}'].join(', '), '${made['waste_cft']}']));
      setState(() => _gen++);
    }
  }

  /// Pieces sawn or issued for a job that came back unused.
  Future<void> _returnFromJob(Map lot) async {
    final api = AppScope.of(context).session.api;
    List jobs = [];
    if (!await guard(context, () async => jobs = (await api.getJson('/timber/open-jobs') as List?) ?? []) || !mounted) return;
    if (jobs.isEmpty) return snack(context, 'No job is open.'.tr);
    final v = await showForm(context, 'Return pieces from a job'.tr, [
      F('job_id', 'Job'.tr, kind: K.choice, required: true, choices: [
        for (final j in jobs.cast<Map>()) ('${j['job_number']} ${j['what'] ?? ''}'.trim(), j['id']),
      ]),
      F('pieces', 'Pieces coming back'.tr, kind: K.number, required: true, initial: 1),
    ], ok: 'Return'.tr);
    if (v == null || !mounted) return;
    await _post('/timber/lots/${lot['id']}/return-from-job', {'job_id': v['job_id'], 'pieces': numOf(v['pieces']).toInt()}, 'Saved'.tr);
  }

  /// The yard's licence number, and the register of timber in and out for a period (PDF).
  Future<void> _register(_Data d) async {
    final s = AppScope.of(context).session;
    final api = s.api;
    final yards = [for (final p in d.places) if (s.can(_move, p['id']) || s.can(_receive, p['id']) || s.can(_master)) p];
    if (yards.isEmpty) return snack(context, 'No yard to show.'.tr);
    final now = DateTime.now();
    final v = await showForm(context, 'Timber register'.tr, [
      _choice('place_id', 'Yard'.tr, _named(yards), yards.first['id']),
      F('start', 'From'.tr, kind: K.date, initial: isoDate(DateTime(now.year, now.month, 1))),
      F('end', 'To'.tr, kind: K.date, initial: isoDate(now)),
    ], ok: 'Make the register'.tr);
    if (v == null || !mounted) return;
    await openPdf(context, Uri(path: '/timber/register.pdf', queryParameters: {
      'place_id': '${v['place_id']}', 'start_date': '${v['start']}', 'end_date': '${v['end']}'}).toString(), 'timber-register');
    if (!mounted) return;
    // the licence number printed on it
    Map cur = {};
    await guard(context, () async => cur = (await api.getJson('/timber/yards/${v['place_id']}/licence') as Map?) ?? {});
    if (!mounted || !s.can(_master)) return;
    final l = await showForm(context, 'Yard licence number'.tr, [F('licence_no', 'Licence number'.tr, initial: cur['licence_no'])],
        about: 'Printed on the register. Leave as it is if it is right.'.tr);
    if (l != null && mounted) {
      await guard(context, () async => api.putJson('/timber/yards/${v['place_id']}/licence', {'licence_no': l['licence_no']}), done: 'Saved'.tr);
    }
  }

  void _actions(_Data d, Map lot) {
    final s = AppScope.of(context).session;
    final live = lot['status'] == 'in_stock';
    actionSheet(context, '${lot['lot_code']}', [
      ('Ledger: everything that happened to this lot'.tr, () => _ledger(d, lot)),
      if (live && s.can(_move, lot['place_id'])) ...[
        ('Move to another bay or yard'.tr, () => _moveLot(d, lot)),
        ('Dry: change the seasoning'.tr, () => _dry(lot)),
      ],
      if (live && s.can(_issue, lot['place_id'])) ...[
        ('Issue pieces to a job'.tr, () => _pieces(lot, 'issue', 'Issue'.tr)),
        ('Write off: lost, rotted or cut to waste'.tr, () => _pieces(lot, 'write-off', 'Write off'.tr)),
        ('Count: set the pieces after a stock count'.tr, () => _pieces(lot, 'adjust', 'Count'.tr)),
        ('Return pieces from a job'.tr, () => _returnFromJob(lot)),
        if ('${lot['form']}' == 'log') ('Saw the logs into sizes'.tr, () => _saw(lot)),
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
        '{0} piece(s) · {1} cft ({2} m³)'.trf([lot['pieces'], numOf(lot['cft']).toStringAsFixed(3), numOf(lot['m3']).toStringAsFixed(2)]),
        '${placeName(d.places, lot['place_id'])}${bay.isEmpty ? '' : ', $bay'} · ${seasoningWord(lot['seasoning'])}'
            '${lot['status'] == 'in_stock' ? '' : ' · ${_statusWords[lot['status']] ?? lot['status']}'}',
        if (lot['permit_no'] != null) 'Papers: {0}'.trf([lot['permit_no']]),
      ],
      trailing: expired
          ? Text('Papers expired'.tr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: badRed))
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
          Expanded(child: _filter('All yards'.tr, _yard, d.places, (v) => setState(() => _yard = v))),
          const SizedBox(width: 10),
          Expanded(child: _filter('All species'.tr, _species, d.species, (v) => setState(() => _species = v))),
        ]),
        gap(),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String?>(
              initialValue: _season,
              isExpanded: true,
              items: [
                DropdownMenuItem(value: null, child: Text('Any seasoning'.tr)),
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
          decoration: InputDecoration(labelText: 'Lot code'.tr, prefixIcon: Icon(Icons.search)),
          onFieldSubmitted: (v) => setState(() => _code = v.trim()),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    return Screen(
      title: 'Timber yard'.tr,
      fab: s.can(_receive) ? addFab('Receive a lot'.tr, _book) : null,
      body: Loader<_Data>(
        key: ValueKey('$_gen|$_yard|$_species|$_season|$_status|$_code'),
        load: _load,
        builder: (c, d, reload) {
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            hint(summaryText(d.summary)),
            if (d.yieldSummary != null && (numOf(d.yieldSummary!['logs_received_cft']) > 0 || numOf(d.yieldSummary!['sawn_from_logs_cft']) > 0)) ...[
              gap(4),
              hint('Yield: logs ${numOf(d.yieldSummary!['logs_received_cft']).toStringAsFixed(1)} cft · sawn ${numOf(d.yieldSummary!['sawn_from_logs_cft']).toStringAsFixed(1)} cft'
                  '${d.yieldSummary!['overall_yield_percent'] != null ? ' (${numOf(d.yieldSummary!['overall_yield_percent']).toStringAsFixed(1)}%)' : ''}'),
            ],
            gap(),
            Wrap(spacing: 8, children: [
              OutlinedButton(
                onPressed: () => openPdf(
                    c, stockPdfPath(_status, yard: _yard, species: _species, seasoning: _season, code: _code), 'timber-stock'),
                child: Text('Print stock'.tr),
              ),
              OutlinedButton(onPressed: () => openPdf(c, '/timber/prices.pdf', 'timber-price-list'), child: Text('Price list'.tr)),
              OutlinedButton(onPressed: () => _register(d), child: Text('Register'.tr)),
              if (s.can(_master))
                OutlinedButton(
                  onPressed: () async {
                    await pushScoped(context, const TimberMastersScreen());
                    if (mounted) setState(() => _gen++);
                  },
                  child: Text('Species and grades'.tr),
                ),
            ]),
            gap(),
            ..._filters(d),
            gap(),
            if (d.lots.isEmpty) hint('No lots match.'.tr),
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
    final v = await showForm(context, title, fields, ok: 'Add'.tr);
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => await api.postJson(path, {...v, ...more}), done: 'Added'.tr) && mounted) await reload();
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Species and grades'.tr,
        body: Loader<(List<Map>, List<Map>)>(
          load: (api) async => (
            ((await api.getJson('/timber/species')) as List).cast<Map>(),
            ((await api.getJson('/timber/grades')) as List).cast<Map>(),
          ),
          builder: (c, d, reload) {
            final (species, grades) = d;
            return ListView(padding: const EdgeInsets.all(16), children: [
              heading('Species'.tr),
              for (final x in species) _spaced(RowCard(title: '${x['name']}', lines: ['${x['local_name'] ?? ''}'])),
              OutlinedButton(
                onPressed: () => _add('/timber/species', 'Add species'.tr,
                    [F('name', 'Name'.tr, required: true), F('local_name', 'Local name (optional)'.tr)], reload),
                child: Text('Add species'.tr),
              ),
              heading('Grades'.tr),
              for (final x in grades) _spaced(RowCard(title: '${x['name']}')),
              OutlinedButton(
                onPressed: () => _add('/timber/grades', 'Add grade'.tr, [F('name', 'Grade, e.g. Premium, A, B'.tr, required: true)],
                    reload, {'sort_order': grades.length + 1}),
                child: Text('Add grade'.tr),
              ),
            ]);
          },
        ),
      );
}

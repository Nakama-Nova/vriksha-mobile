import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'places_screen.dart' show placeName, qtyText;
import '../lang.dart';

const _read = 'labour:casual:read';
const _mark = 'labour:casual:mark';
const _write = 'labour:casual:write';
const _pay = 'labour:casual:pay';

/// What part of a day was worked; "0" takes the mark off (the desktop's PORTIONS).
List<(String, String)> get portions => [('—', '0'), ('Half day'.tr, '0.5'), ('Full day'.tr, '1'), ('Day and a half'.tr, '1.5'), ('Double'.tr, '2')];
List<(String, String)> get _methods => [('Cash'.tr, 'cash'), ('UPI'.tr, 'upi'), ('Bank'.tr, 'bank')];
List<(String, Object?)> get _cycles => <(String, Object?)>[('Paid daily'.tr, 'daily'), ('Paid weekly'.tr, 'weekly')];

double dayAmount(Object? portion, Object? rate, Object? extra) {
  final p = numOf(portion).toDouble();
  if (p <= 0) return 0;
  return ((numOf(rate) * p + numOf(extra)) * 100).round() / 100;
}

/// One worker on the day's sheet, and what the server held when it was loaded.
class DayLine {
  DayLine(Map row)
      : worker = row['worker'] as Map,
        day = row['day'] as Map? ?? const {} {
    portion = qtyText(day['portion']);
    rate = '${day['rate'] ?? worker['day_rate']}';
    extra = '${day['extra'] ?? 0}';
    note = '${day['note'] ?? ''}';
    _before = _state;
  }
  final Map worker;
  final Map day;
  late String portion, rate, extra, note;
  late final String _before;

  bool get paid => day['payment_id'] != null;
  double get amount => dayAmount(portion, rate, extra);

  // not marked: the rest does not matter
  String get _state => numOf(portion) == 0
      ? '0'
      : [numOf(portion), numOf(rate), numOf(extra)].map((n) => n.toDouble()).join('|') + note.trim();

  bool get changed => !paid && _state != _before;

  /// What PUT /labour/days takes. A building left out stays as it was.
  Map<String, Object?> body(String place, String date, [Object? building]) => {
        'building_id': ?building,
        'worker_id': worker['id'],
        'place_id': place,
        'work_date': date,
        'portion': portion,
        'rate': numOf(rate).toStringAsFixed(2),
        'extra': numOf(extra).toStringAsFixed(2),
        'note': note.trim().isEmpty ? null : note.trim(),
      };
}

/// What is wrong with the worker form, or null (the desktop's WorkerDialog).
String? workerProblem(Map<String, Object?> v) {
  if ('${v['name'] ?? ''}'.trim().length < 2) return 'Enter the name.'.tr;
  if (v['place_id'] == null) return 'Add a place first.'.tr;
  return numOf(v['day_rate']) > 0 ? null : 'Enter the rate for a day.'.tr;
}

class _Data {
  _Data(this.places, this.workers, this.dues, this.payments, this.buildings, this.place, this.lines);
  final List<Map> places, workers, dues, payments, buildings;
  final String? place; // the place whose sheet this is
  final List<DayLine> lines;
}

/// Daily labour (coolies): mark who came on the day's sheet, pay what is owed, and keep
/// the list of workers. The desktop's Daily labour screen.
class LabourScreen extends StatefulWidget {
  const LabourScreen({super.key});
  @override
  State<LabourScreen> createState() => _LabourScreenState();
}

class _LabourScreenState extends State<LabourScreen> {
  int _view = 0; // 0 the day's sheet, 1 to pay, 2 workers
  String? _place;
  DateTime _day = DateTime.now();
  Object? _building;
  int _gen = 0;
  bool _saving = false;

  void _reload() => setState(() => _gen++);

  Future<_Data> _load(ApiClient api) async {
    final s = AppScope.of(context).session;
    Future<List<Map>> list(String path, [Map<String, String>? query]) async =>
        ((await api.getJson(path, query)) as List).cast<Map>();
    final places = [
      for (final p in await list('/plant-units/'))
        if (p['is_active'] != false && s.can(_read, p['id'])) p
    ];
    final workers = await list('/labour/workers', {'all': 'true'});
    var buildings = <Map>[];
    if (s.can('demolition:building:read')) {
      try {
        buildings = [for (final b in await list('/demolition/buildings')) if (b['status'] != 'closed') b];
      } on ApiException {
        // an older server: coolies still work without it
      }
    }
    // the chosen place, else one that has workers
    final ids = [for (final p in places) '${p['id']}'];
    String? place = ids.contains(_place) ? _place : null;
    for (final w in workers) {
      if (place == null && w['is_active'] != false && ids.contains('${w['place_id']}')) place = '${w['place_id']}';
    }
    place ??= ids.isEmpty ? null : ids.first;
    final sheet = place == null ? <Map>[] : await list('/labour/sheet', {'place_id': place, 'date': isoDate(_day)});
    return _Data(places, workers, await list('/labour/dues'), await list('/labour/payments'), buildings, place,
        [for (final r in sheet) DayLine(r)]);
  }

  // ---- the day ----

  Future<void> _pickDay() async {
    final d = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (d != null) setState(() => _day = d);
  }

  Future<void> _details(DayLine line) async {
    final v = await showForm(context, '${line.worker['name']}', [
      F('rate', 'Rate for a day'.tr, kind: K.money, initial: line.rate, required: true),
      F('extra', 'Extra'.tr, kind: K.money, initial: numOf(line.extra) == 0 ? null : line.extra),
      F('note', 'Note'.tr, initial: line.note),
    ], ok: 'Done'.tr);
    if (v == null || !mounted) return;
    setState(() {
      line.rate = '${v['rate']}';
      line.extra = '${v['extra'] ?? 0}';
      line.note = '${v['note'] ?? ''}';
    });
  }

  Future<void> _saveDay(_Data d) async {
    final building = d.buildings.any((b) => b['id'] == _building) ? _building : null;
    final bodies = [for (final l in d.lines) if (l.changed) l.body(d.place!, isoDate(_day), building)];
    if (bodies.isEmpty) return snack(context, 'Nothing has changed'.tr);
    final api = AppScope.of(context).session.api;
    setState(() => _saving = true);
    await guard(context, () async {
      for (final b in bodies) {
        await api.putJson('/labour/days', b);
      }
    }, done: 'Saved'.tr);
    // some rows may have been saved even after a failure: show what the server has
    if (mounted) {
      setState(() {
        _saving = false;
        _gen++;
      });
    }
  }

  List<Widget> _sheet(_Data d) {
    final mayMark = d.place != null && AppScope.of(context).session.can(_mark, d.place);
    final came = d.lines.where((l) => l.amount > 0);
    return [
      if (d.places.isNotEmpty)
        DropdownButtonFormField<String>(
          key: ValueKey('place${d.place}'),
          initialValue: d.place,
          isExpanded: true,
          decoration: InputDecoration(labelText: 'Place'.tr),
          items: [for (final p in d.places) DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}'))],
          onChanged: (v) => setState(() => _place = v),
        ),
      gap(),
      OutlinedButton.icon(onPressed: _pickDay, icon: const Icon(Icons.calendar_today, size: 18), label: Text(niceDate(_day))),
      if (d.buildings.isNotEmpty) ...[
        gap(),
        DropdownButtonFormField<Object?>(
          initialValue: d.buildings.any((b) => b['id'] == _building) ? _building : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: 'Marks saved now count on'.tr),
          items: [
            DropdownMenuItem(value: null, child: Text('No demolition building'.tr)),
            for (final b in d.buildings)
              DropdownMenuItem(value: b['id'], child: Text('${b['code']}  ${b['name']}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => _building = v,
        ),
      ],
      gap(12),
      Text(
        d.lines.isEmpty
            ? 'No workers at this place yet: add them under Workers.'.tr
            : '{0} came, {1} for the day'.trf([came.length, rupees(came.fold<double>(0, (a, l) => a + l.amount))]),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      gap(),
      for (final line in d.lines) Padding(padding: const EdgeInsets.only(bottom: 8), child: _lineCard(line, mayMark)),
      if (mayMark && d.lines.isNotEmpty) ...[
        OutlinedButton(
          onPressed: () => setState(() {
            for (final l in d.lines) {
              if (!l.paid && numOf(l.portion) == 0 && l.worker['is_active'] != false) l.portion = '1';
            }
          }),
          child: Text('Everyone full day'.tr),
        ),
        gap(),
        FilledButton(onPressed: _saving ? null : () => _saveDay(d), child: Text('Save the day'.tr)),
      ],
    ];
  }

  Widget _lineCard(DayLine line, bool mayMark) {
    final open = mayMark && !line.paid;
    final known = portions.any((p) => p.$2 == line.portion);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${line.worker['name']}${line.paid ? '  (paid)'.tr : ''}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
            Text(line.amount > 0 ? rupees(line.amount) : '', style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
          Row(children: [
            DropdownButton<String>(
              value: line.portion,
              underline: const SizedBox.shrink(),
              items: [
                for (final p in portions) DropdownMenuItem(value: p.$2, child: Text(p.$1)),
                // a part of a day entered elsewhere stays selectable
                if (!known) DropdownMenuItem(value: line.portion, child: Text('{0} day'.trf([line.portion]))),
              ],
              onChanged: open ? (v) => setState(() => line.portion = v ?? '0') : null,
            ),
            const Spacer(),
            if (open) TextButton(onPressed: () => _details(line), child: Text('Rate, extra, note'.tr)),
          ]),
          hint([
            'Rate {0}'.trf([rupees(line.rate)]),
            if (numOf(line.extra) > 0) 'extra {0}'.trf([rupees(line.extra)]),
            if (line.note.isNotEmpty) line.note,
          ].join('  ·  ')),
        ]),
      ),
    );
  }

  // ---- paying ----

  Future<void> _payDue(Map due, String method) async {
    final api = AppScope.of(context).session.api;
    await guard(context, () async {
      final p = await api.postJson('/labour/payments', {
        'worker_id': due['worker_id'],
        'place_id': due['place_id'],
        'upto': due['upto'],
        'method': method,
        'expected': '${due['amount']}', // refused if the amount has moved since
      });
      if (!mounted) return;
      final till = p is Map && p['from_till'] == true ? ' It was taken out of the open till.'.tr : '';
      snack(context, '{0} was paid {1}.{2}'.trf([due['name'], rupees(due['amount']), till]));
    });
    if (mounted) _reload();
  }

  Future<void> _undo(Map payment) async {
    final v = await showForm(context, 'Undo {0} to {1}'.trf([rupees(payment['amount']), payment['name']]),
        [F('reason', 'Why? (kept on record)'.tr, required: true)], ok: 'Undo'.tr);
    if (v == null || !mounted) return;
    final why = '${v['reason']}'.trim();
    if (why.length < 3) return snack(context, 'Say why, in a few words.'.tr);
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.postJson('/labour/payments/${payment['id']}/void', {'reason': why}))) {
      if (mounted) _reload();
    }
  }

  List<Widget> _toPay(_Data d) {
    final s = AppScope.of(context).session;
    return [
      if (d.dues.isEmpty) hint('Nothing is owed.'.tr),
      for (final x in d.dues)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RowCard(
            title: '${x['name']}',
            lines: [
              '${placeName(d.places, x['place_id'])}  ·  ${x['pay_cycle'] == 'weekly' ? 'Weekly'.tr : 'Daily'.tr}',
              '{0} days, {1} to {2}'.trf([qtyText(x['days']), showDate(x['from_date']), showDate(x['upto'])]),
              x['due_now'] == true ? 'Due now'.tr : 'At week end'.tr,
            ],
            trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(rupees(x['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
              if (s.can(_pay, x['place_id'])) Text('Pay'.tr, style: TextStyle(color: brandGold, fontWeight: FontWeight.w600)),
            ]),
            onTap: s.can(_pay, x['place_id'])
                ? () => actionSheet(context, 'Pay {0} {1}'.trf([x['name'], rupees(x['amount'])]), [
                      for (final m in _methods) ('Paid by {0}'.trf([m.$1]), () => _payDue(x, m.$2)),
                    ])
                : null,
          ),
        ),
      if (d.payments.isNotEmpty) heading('Recent payments'.tr),
      for (final p in d.payments)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RowCard(
            title: '${p['name']}',
            lines: [
              '{0}  ·  {1} days  ·  {2}'.trf([showDate(p['paid_on']), qtyText(p['days']), _methods.firstWhere((m) => m.$2 == p['method'], orElse: () => ('${p['method']}', '')).$1]),
              if (p['voided'] == true) 'Undone'.tr,
              if (p['voided'] != true && s.can(_pay, p['place_id'])) 'Tap to undo'.tr,
            ],
            trailing: Text(rupees(p['amount']),
                style: TextStyle(fontWeight: FontWeight.w700, decoration: p['voided'] == true ? TextDecoration.lineThrough : null)),
            onTap: p['voided'] != true && s.can(_pay, p['place_id']) ? () => _undo(p) : null,
          ),
        ),
    ];
  }

  // ---- workers ----

  Future<void> _editWorker(_Data d, [Map? w]) async {
    final s = AppScope.of(context).session;
    final places = [for (final p in d.places) if (s.can(_write, p['id'])) ('${p['name']}', p['id'] as Object?)];
    final v = await showForm(context, w == null ? 'Add worker'.tr : 'Edit worker'.tr, [
      F('name', 'Name'.tr, initial: w?['name'], required: true),
      F('phone', 'Phone'.tr, initial: w?['phone']),
      F('place_id', 'Works at'.tr,
          kind: K.choice, choices: places, initial: places.any((p) => p.$2 == w?['place_id']) ? (w?['place_id']) : null, required: true),
      F('day_rate', 'Rate for a day'.tr, kind: K.money, initial: w?['day_rate'], required: true),
      F('pay_cycle', 'Paid'.tr, kind: K.choice, choices: _cycles, initial: w?['pay_cycle'] ?? 'daily'),
      F('notes', 'Notes'.tr, initial: w?['notes']),
      F('is_active', 'Still working with us'.tr, kind: K.flag, initial: w?['is_active'] ?? true),
    ]);
    if (v == null || !mounted) return;
    final problem = workerProblem(v);
    if (problem != null) return snack(context, problem);
    final body = {...v, 'day_rate': numOf(v['day_rate']).toStringAsFixed(2)};
    final api = AppScope.of(context).session.api;
    if (await guard(context,
        () async => w == null ? api.postJson('/labour/workers', body) : api.putJson('/labour/workers/${w['id']}', body),
        done: 'Saved'.tr)) {
      if (mounted) _reload();
    }
  }

  List<Widget> _people(_Data d) {
    final s = AppScope.of(context).session;
    return [
      if (d.places.any((p) => s.can(_write, p['id']))) ...[
        FilledButton.icon(onPressed: () => _editWorker(d), icon: const Icon(Icons.add), label: Text('Add worker'.tr)),
        gap(12),
      ],
      if (d.workers.isEmpty) hint('No workers yet.'.tr),
      for (final w in d.workers)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RowCard(
            title: '${w['name']}',
            lines: [
              '${w['phone'] ?? ''}',
              placeName(d.places, w['place_id']),
              '{0} a day  ·  {1}'.trf([rupees(w['day_rate']), w['pay_cycle'] == 'weekly' ? 'Weekly'.tr : 'Daily'.tr]),
              if (w['is_active'] == false) 'Switched off'.tr,
            ],
            onTap: s.can(_write, w['place_id']) ? () => _editWorker(d, w) : null,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Daily labour'.tr,
        body: Loader<_Data>(
          key: ValueKey('$_gen|$_place|${isoDate(_day)}'),
          load: _load,
          builder: (c, d, reload) => ListView(padding: const EdgeInsets.all(16), children: [
            SegmentedButton<int>(
              segments: [
                ButtonSegment(value: 0, label: Text('The day'.tr)),
                ButtonSegment(value: 1, label: Text('To pay'.tr)),
                ButtonSegment(value: 2, label: Text('Workers'.tr)),
              ],
              selected: {_view},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _view = v.first),
            ),
            gap(12),
            ...switch (_view) { 0 => _sheet(d), 1 => _toPay(d), _ => _people(d) },
          ]),
        ),
      );
}

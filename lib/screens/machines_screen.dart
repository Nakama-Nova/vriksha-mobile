import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../lang.dart';

const _dueSoonDays = 14;
Map<String, String> get _statusWords => {
  'active': 'Working'.tr,
  'down': 'Stopped'.tr,
  'retired': 'Retired'.tr,
  'available': 'Available'.tr,
  'issued': 'Handed out'.tr,
  'broken': 'Broken'.tr,
  'lost': 'Lost'.tr,
};
List<(String, Object?)> get _conditions => <(String, Object?)>[('New'.tr, 'new'), ('Good'.tr, 'good'), ('Worn'.tr, 'worn'), ('Damaged'.tr, 'damaged')];

Color machineStatusColour(Object? s) => switch (s) {
      'active' || 'available' => okGreen,
      'down' || 'broken' || 'lost' => badRed,
      'issued' => const Color(0xFFD9822B),
      _ => textMuted,
    };

DateTime? _day(Object? v) {
  final s = '${v ?? ''}';
  if (s.length < 10) return null;
  final d = DateTime.tryParse(s.substring(0, 10));
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// 'overdue', 'soon' (within two weeks) or '' for a machine that is not retired.
String dueState(Map m, [DateTime? today]) {
  if (m['status'] == 'retired') return '';
  if (m['service_overdue'] == true) return 'overdue';
  final due = _day(m['service_due_on']);
  final now = today ?? DateTime.now();
  if (due != null && due.difference(DateTime(now.year, now.month, now.day)).inDays <= _dueSoonDays) return 'soon';
  return '';
}

/// Machines and tools. Machines: what each is worth now, when it is next due for service,
/// record a service or repair, mark it stopped and working again. Tools: who has which tool,
/// hand one out, take it back (fine, damaged or lost). Owner and manager manage both; the
/// achari can see tools.
class MachinesScreen extends StatefulWidget {
  const MachinesScreen({super.key});
  @override
  State<MachinesScreen> createState() => _MachinesScreenState();
}

class _MachinesScreenState extends State<MachinesScreen> {
  int _view = 0; // 0 machines, 1 tools
  String _machineChip = 'all';
  String _toolChip = 'all';
  String _search = '';
  int _gen = 0;
  List _places = [];
  Map<String, String> _staff = {};

  Future<(List, List, List, Map<String, String>)> _load(ApiClient api, bool manage) async {
    final places = await api.getJson('/plant-units/') as List;
    final machines = manage ? await api.getJson('/machines/', {'limit': '200'}) as List : [];
    final tools = await api.getJson('/tools/', {'limit': '200'}) as List;
    final staff = <String, String>{};
    if (manage) {
      for (final u in await api.getJson('/auth/') as List) {
        staff['${u['id']}'] = '${u['full_name'] ?? u['username']}';
      }
    }
    return (places, machines, tools, staff);
  }

  ApiClient get _api => AppScope.of(context).session.api;
  void _refresh() => setState(() => _gen++);

  List<(String, Object?)> get _placeChoices => [
        ('Not set'.tr, null),
        for (final p in _places) ('${p['name']}', '${p['id']}'),
      ];

  double? _positive(Object? v) => numOf(v) > 0 ? numOf(v).toDouble() : null;

  // ---- machines -----------------------------------------------------------
  Future<void> _saveMachine([Map? m]) async {
    final editing = m != null;
    final canSetStatus = m != null && m['status'] != 'down'; // Stopped is set with its own button
    final v = await showForm(context, editing ? 'Edit machine'.tr : 'Add machine'.tr, [
      F('tag', 'Tag'.tr, required: true, initial: m?['tag'], hint: 'Number painted on the machine, e.g. M-01'.tr),
      F('name', 'Name'.tr, required: true, initial: m?['name'], hint: 'e.g. Table saw'.tr),
      F('make_model', 'Make / model'.tr, initial: m?['make_model']),
      F('serial_number', 'Serial number'.tr, initial: m?['serial_number']),
      F('location_id', 'Kept at'.tr, kind: K.choice, choices: _placeChoices, initial: m?['location_id']),
      F('purchase_date', 'Bought on'.tr, kind: K.optDate, initial: m?['purchase_date']),
      F('purchase_cost', 'Bought for'.tr, kind: K.money, initial: m?['purchase_cost']),
      F('useful_life_years', 'Lasts about (years)'.tr, kind: K.number, initial: m?['useful_life_years']),
      F('salvage_value', 'Worth at the end'.tr, kind: K.money, initial: m?['salvage_value']),
      F('maintenance_every_days', 'Service every (days)'.tr, kind: K.number, initial: m?['maintenance_every_days'], hint: 'empty = no schedule'.tr),
      F('notes', 'Notes'.tr, initial: m?['notes']),
      if (canSetStatus)
        F('status', 'Status'.tr, kind: K.choice, initial: m['status'] == 'retired' ? 'retired' : 'active', choices: [
          ('Working'.tr, 'active'),
          ('Retired (no longer used)'.tr, 'retired'),
        ]),
    ]);
    if (v == null || !mounted) return;
    final life = _positive(v['useful_life_years']);
    final every = _positive(v['maintenance_every_days']);
    final body = {
      'tag': v['tag'],
      'name': v['name'],
      'make_model': v['make_model'],
      'serial_number': v['serial_number'],
      'location_id': v['location_id'],
      'purchase_date': v['purchase_date'],
      'purchase_cost': _positive(v['purchase_cost'])?.toStringAsFixed(2),
      'useful_life_years': life?.round(),
      'salvage_value': numOf(v['salvage_value']).toDouble().toStringAsFixed(2),
      'maintenance_every_days': every?.round(),
      'notes': v['notes'],
      if (canSetStatus) 'status': v['status'],
    };
    final api = _api;
    if (await guard(context, () async => editing ? api.putJson('/machines/${m['id']}', body) : api.postJson('/machines/', body),
        done: 'Saved'.tr)) {
      _refresh();
    }
  }

  Future<void> _service(Map m) async {
    final v = await showForm(context, 'Service: {0}'.trf([m['name']]), [
      F('kind', 'What'.tr, kind: K.choice, initial: 'scheduled', choices: [('Scheduled service'.tr, 'scheduled'), ('Repair'.tr, 'repair')]),
      F('performed_on', 'Date'.tr, kind: K.date),
      F('cost', 'Cost'.tr, kind: K.money),
      F('done_by', 'Done by'.tr, hint: 'optional'.tr),
      F('description', 'What was done'.tr, hint: 'optional'.tr),
    ], ok: 'Record'.tr);
    if (v == null || !mounted) return;
    final api = _api;
    if (await guard(
        context,
        () async => api.postJson('/machines/${m['id']}/maintenance', {
              'kind': v['kind'],
              'performed_on': v['performed_on'],
              'cost': numOf(v['cost']).toDouble().toStringAsFixed(2),
              'done_by': v['done_by'],
              'description': v['description'],
            }),
        done: 'Recorded'.tr)) {
      _refresh();
    }
  }

  Future<void> _stopped(Map m) async {
    final v = await showForm(context, 'Machine stopped'.tr, [F('reason', 'What happened to {0}?'.trf([m['name']]), hint: 'optional'.tr)],
        ok: 'Mark stopped'.tr);
    if (v == null || !mounted) return;
    final api = _api;
    if (await guard(context, () async => api.postJson('/machines/${m['id']}/downtime', {'reason': v['reason']}),
        done: '{0} marked stopped'.trf([m['name']]))) {
      _refresh();
    }
  }

  Future<void> _working(Map m) async {
    final api = _api;
    if (await guard(context, () async => api.postJson('/machines/${m['id']}/downtime/end'), done: '{0} is working again'.trf([m['name']]))) {
      _refresh();
    }
  }

  Future<void> _machineHistory(Map m) async {
    final api = _api;
    List maint, down;
    try {
      maint = await api.getJson('/machines/${m['id']}/maintenance') as List;
      down = await api.getJson('/machines/${m['id']}/downtime') as List;
    } on ApiException catch (e) {
      if (e.status != 401 && mounted) snack(context, e.message);
      return;
    }
    if (!mounted) return;
    await infoSheet(context, '${m['tag']} · ${m['name']}', [
      kv('Status'.tr, _statusWords['${m['status']}'] ?? '${m['status']}', color: machineStatusColour(m['status'])),
      if (m['make_model'] != null) kv('Make / model'.tr, '${m['make_model']}'),
      if (m['serial_number'] != null) kv('Serial number'.tr, '${m['serial_number']}'),
      if (m['location_id'] != null) kv('Kept at'.tr, placeNameOf(_places, m['location_id'])),
      if (m['purchase_date'] != null) kv('Bought on'.tr, showDate(m['purchase_date'])),
      if (m['purchase_cost'] != null) kv('Bought for'.tr, rupees(m['purchase_cost'])),
      kv('Worth now'.tr, m['book_value'] == null ? '—' : rupees(m['book_value'])),
      kv('Next service'.tr, '${m['service_due_on'] ?? '—'}'),
      kv('Spent on service'.tr, rupees(m['maintenance_spent'])),
      if (m['notes'] != null) hint('${m['notes']}'),
      gap(10),
      heading('Services and repairs ({0})'.trf([maint.length])),
      if (maint.isEmpty) hint('None yet.'.tr),
      for (final r in maint.cast<Map>())
        RowCard(
          title: '${r['kind'] == 'repair' ? 'Repair'.tr : 'Service'.tr} · ${r['performed_on']}',
          lines: [rupees(r['cost']), '${r['done_by'] ?? ''}', '${r['description'] ?? ''}'],
        ),
      gap(10),
      heading('Stoppages ({0})'.trf([down.length])),
      if (down.isEmpty) hint('None.'.tr),
      for (final r in down.cast<Map>())
        RowCard(
          title: 'Stopped {0}'.trf([showTime(r['started_at'])]),
          lines: [r['ended_at'] == null ? 'Still stopped'.tr : 'Working again {0}'.trf([showTime(r['ended_at'])]), '${r['reason'] ?? ''}'],
        ),
    ]);
  }

  // ---- tools --------------------------------------------------------------
  Future<void> _saveTool([Map? t]) async {
    final editing = t != null;
    final canSetStatus = t != null && (t['status'] == 'available' || t['status'] == 'retired');
    final v = await showForm(context, editing ? 'Edit tool'.tr : 'Add tool'.tr, [
      F('tag', 'Tag'.tr, required: true, initial: t?['tag'], hint: 'Number marked on the tool, e.g. T-01'.tr),
      F('name', 'Name'.tr, required: true, initial: t?['name'], hint: 'e.g. Chisel set'.tr),
      F('category', 'Category'.tr, initial: t?['category']),
      F('condition', 'Condition'.tr, kind: K.choice, choices: _conditions, initial: t?['condition'] ?? 'good'),
      F('location_id', 'Kept at'.tr, kind: K.choice, choices: _placeChoices, initial: t?['location_id']),
      F('purchase_date', 'Bought on'.tr, kind: K.optDate, initial: t?['purchase_date']),
      F('purchase_cost', 'Bought for'.tr, kind: K.money, initial: t?['purchase_cost']),
      F('notes', 'Notes'.tr, initial: t?['notes']),
      if (canSetStatus)
        F('status', 'Status'.tr, kind: K.choice, initial: t['status'], choices: [
          ('Available'.tr, 'available'),
          ('Retired (no longer used)'.tr, 'retired'),
        ]),
    ]);
    if (v == null || !mounted) return;
    final body = {
      'tag': v['tag'],
      'name': v['name'],
      'category': v['category'],
      'condition': v['condition'],
      'location_id': v['location_id'],
      'purchase_date': v['purchase_date'],
      'purchase_cost': _positive(v['purchase_cost'])?.toStringAsFixed(2),
      'notes': v['notes'],
      if (canSetStatus) 'status': v['status'],
    };
    final api = _api;
    if (await guard(context, () async => editing ? api.putJson('/tools/${t['id']}', body) : api.postJson('/tools/', body),
        done: 'Saved'.tr)) {
      _refresh();
    }
  }

  Future<void> _handOut(Map t) async {
    if (_staff.isEmpty) return snack(context, 'There are no staff accounts to hand a tool to.'.tr);
    final v = await showForm(
        context,
        'Hand out'.tr,
        [F('user', 'Who is taking {0}?'.trf([t['name']]), kind: K.choice, required: true, choices: [for (final e in _staff.entries) (e.value, e.key)])],
        ok: 'Hand out'.tr);
    if (v == null || !mounted) return;
    final api = _api;
    if (await guard(context, () async => api.postJson('/tools/${t['id']}/issue', {'user_id': v['user'], 'notes': null}),
        done: 'Handed out'.tr)) {
      _refresh();
    }
  }

  Future<void> _takeBack(Map t) async {
    final v = await showForm(
        context,
        'Take back'.tr,
        [
          F('outcome', '{0} is:'.trf([t['name']]), kind: K.choice, initial: 'ok', choices: [
            ('Returned in good order'.tr, 'ok'),
            ('Returned damaged'.tr, 'damaged'),
            ('Lost'.tr, 'lost'),
          ])
        ],
        ok: 'Take back'.tr);
    if (v == null || !mounted) return;
    final api = _api;
    if (await guard(context, () async => api.postJson('/tools/${t['id']}/return', {'outcome': v['outcome'], 'notes': null}),
        done: 'Recorded'.tr)) {
      _refresh();
    }
  }

  Future<void> _toolHistory(Map t) async {
    final api = _api;
    List rows;
    try {
      rows = await api.getJson('/tools/${t['id']}/history') as List;
    } on ApiException catch (e) {
      if (e.status != 401 && mounted) snack(context, e.message);
      return;
    }
    if (!mounted) return;
    final outcome = {'ok': 'Fine'.tr, 'damaged': 'Damaged'.tr, 'lost': 'Lost'.tr};
    await infoSheet(context, '${t['tag']} · ${t['name']}', [
      if (rows.isEmpty) hint('Nobody has had it yet.'.tr),
      for (final r in rows.cast<Map>())
        RowCard(
          title: '${r['user_name'] ?? ''}',
          lines: [
            'Handed out {0}'.trf([showTime(r['issued_at'])]),
            r['returned_at'] == null ? 'Still out'.tr : 'Back {0}'.trf([showTime(r['returned_at'])]),
            outcome['${r['outcome']}'] ?? '',
          ],
        ),
    ]);
  }

  // ---- screen -------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final manage = AppScope.of(context).session.can('machines:machine:write');
    final onMachines = manage && _view == 0;
    return Screen(
      title: 'Machines and tools'.tr,
      fab: manage ? addFab(onMachines ? 'Add machine'.tr : 'Add tool'.tr, onMachines ? _saveMachine : _saveTool) : null,
      body: Loader<(List, List, List, Map<String, String>)>(
        key: ValueKey(_gen),
        load: (api) => _load(api, manage),
        builder: (c, d, reload) {
          final (places, machines, tools, staff) = d;
          _places = places;
          _staff = staff;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            if (manage) ...[
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 0, label: Text('Machines'.tr)),
                  ButtonSegment(value: 1, label: Text('Tools'.tr)),
                ],
                selected: {_view},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _view = s.first),
              ),
              gap(12),
            ],
            if (onMachines) ..._machines(machines) else ..._tools(tools, manage),
          ]);
        },
      ),
    );
  }

  Widget _chips(List<(String, String, int)> chips, String current, ValueChanged<String> pick) => Wrap(spacing: 8, runSpacing: 4, children: [
        for (final (id, label, n) in chips)
          ChoiceChip(label: Text('$label ($n)'), selected: current == id, onSelected: (_) => pick(id)),
      ]);

  List<Widget> _machines(List machines) {
    final late = machines.where((m) => dueState(m) == 'overdue').toList();
    final down = machines.where((m) => m['status'] == 'down').toList();
    String names(List l) => '${l.take(4).map((m) => m['name']).join(', ')}${l.length > 4 ? '…' : ''}';
    final parts = [
      if (late.isNotEmpty) '{0} overdue for service: {1}'.trf([late.length, names(late)]),
      if (down.isNotEmpty) '{0} stopped: {1}'.trf([down.length, names(down)]),
    ];
    final text = _search.toLowerCase();
    final rows = [
      for (final m in machines)
        if (!(_machineChip == 'due' && dueState(m).isEmpty) &&
            !(const {'down', 'active', 'retired'}.contains(_machineChip) && m['status'] != _machineChip) &&
            (text.isEmpty || ['tag', 'name', 'make_model'].map((k) => '${m[k] ?? ''}').join(' ').toLowerCase().contains(text)))
          m
    ];
    int count(bool Function(Map) f) => machines.where((m) => f(m as Map)).length;
    return [
      if (parts.isNotEmpty) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: badRed.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
          child: Text('⚠️  ${parts.join('   ·   ')}'),
        ),
        gap(12),
      ],
      _chips([
        ('all', 'All'.tr, machines.length),
        ('due', 'Due for service'.tr, count((m) => dueState(m).isNotEmpty)),
        ('down', 'Stopped'.tr, count((m) => m['status'] == 'down')),
        ('active', 'Working'.tr, count((m) => m['status'] == 'active')),
        ('retired', 'Retired'.tr, count((m) => m['status'] == 'retired')),
      ], _machineChip, (id) => setState(() => _machineChip = id)),
      gap(10),
      searchBox((v) => setState(() => _search = v.trim()), 'Search by tag, name or make'.tr),
      gap(12),
      if (rows.isEmpty) hint('No machines here.'.tr),
      for (final m in rows) _machineCard(m as Map),
    ];
  }

  Widget _machineCard(Map m) {
    final state = dueState(m);
    final due = m['service_due_on'];
    final dueLine = switch (state) {
      'overdue' => 'Overdue{0}'.trf([due != null ? ' · $due' : '']),
      'soon' => 'Service soon · {0}'.trf([due]),
      _ => due != null ? 'Next service {0}'.trf([due]) : '',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RowCard(
        title: '${m['tag']} · ${m['name']}',
        lines: ['Worth {0} · spent {1}'.trf([m['book_value'] == null ? '—' : rupees(m['book_value']), rupees(m['maintenance_spent'])]), dueLine],
        trailing: Text(_statusWords['${m['status']}'] ?? '${m['status']}',
            style: TextStyle(color: machineStatusColour(m['status']), fontWeight: FontWeight.w600, fontSize: 12)),
        onTap: () => actionSheet(context, '${m['name']}', [
          ('Record a service or repair'.tr, () => _service(m)),
          if (m['status'] == 'down') ('Working again'.tr, () => _working(m)),
          if (m['status'] == 'active') ('Stopped'.tr, () => _stopped(m)),
          ('History'.tr, () => _machineHistory(m)),
          ('Edit'.tr, () => _saveMachine(m)),
        ]),
      ),
    );
  }

  List<Widget> _tools(List tools, bool manage) {
    final text = _search.toLowerCase();
    final rows = [
      for (final t in tools)
        if ((_toolChip == 'all' || t['status'] == _toolChip) &&
            (text.isEmpty || ['tag', 'name', 'category'].map((k) => '${t[k] ?? ''}').join(' ').toLowerCase().contains(text)))
          t
    ];
    int count(String s) => tools.where((t) => t['status'] == s).length;
    return [
      _chips([
        ('all', 'All'.tr, tools.length),
        ('available', 'Available'.tr, count('available')),
        ('issued', 'Handed out'.tr, count('issued')),
        ('broken', 'Broken'.tr, count('broken')),
        ('lost', 'Lost'.tr, count('lost')),
        ('retired', 'Retired'.tr, count('retired')),
      ], _toolChip, (id) => setState(() => _toolChip = id)),
      gap(10),
      searchBox((v) => setState(() => _search = v.trim()), 'Search by tag, name or category'.tr),
      gap(12),
      if (rows.isEmpty) hint('No tools here.'.tr),
      for (final t in rows.cast<Map>())
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RowCard(
            title: '${t['tag']} · ${t['name']}',
            lines: [
              [t['category'], _conditions.where((c) => c.$2 == t['condition']).map((c) => c.$1).firstOrNull]
                  .where((x) => x != null && '$x'.isNotEmpty)
                  .join(' · '),
              if (t['held_by'] != null) 'With {0}'.trf([_staff['${t['held_by']}'] ?? 'someone']),
            ],
            trailing: Text(_statusWords['${t['status']}'] ?? '${t['status']}',
                style: TextStyle(color: machineStatusColour(t['status']), fontWeight: FontWeight.w600, fontSize: 12)),
            onTap: manage
                ? () => actionSheet(context, '${t['name']}', [
                      if (t['status'] == 'issued') ('Take back'.tr, () => _takeBack(t)),
                      if (t['status'] == 'available') ('Hand out'.tr, () => _handOut(t)),
                      ('History'.tr, () => _toolHistory(t)),
                      ('Edit'.tr, () => _saveTool(t)),
                    ])
                : null,
          ),
        ),
    ];
  }
}

String placeNameOf(List places, Object? id) {
  for (final p in places) {
    if ('${p['id']}' == '$id') return '${p['name']}';
  }
  return 'Unknown place'.tr;
}

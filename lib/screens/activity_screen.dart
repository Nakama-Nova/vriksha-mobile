import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../lang.dart';

const _page = 100;

/// "05 Mar 14:07:09" in the phone's time; anything else is shown as given.
String activityTime(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (d == null) return '${iso ?? ''}';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${niceDate(d).substring(0, 6)} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}

/// What became of a request, in words (the desktop's result_text).
String resultText(int status) {
  if (status < 400) return 'Done'.tr;
  return switch (status) {
    401 => 'Sign-in refused'.tr,
    403 => 'Not allowed'.tr,
    429 => 'Too many tries'.tr,
    _ => status >= 500 ? 'Failed'.tr : 'Refused'.tr,
  };
}

/// What was sent with a change, as "name: Teak, pieces: 4".
String sentText(Object? details) {
  if (details is! Map) return '';
  bool empty(Object? v) => v == null || v == '' || (v is List && v.isEmpty) || (v is Map && v.isEmpty);
  return [for (final e in details.entries) if (!empty(e.value)) '${e.key}: ${e.value}'].join(', ');
}

class _Data {
  _Data(this.lines, this.names, this.places, this.more);
  final List<Map> lines;
  final Map<String, String> names;
  final List places;
  bool more; // there are older lines
}

/// The owner's activity log: pick a day (and a person, or a word) and read who did what,
/// from which device and place. The desktop's Activity screen.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  DateTime _day = DateTime.now();
  String? _person;
  String _find = '';
  bool _busy = false;

  Future<List<Map>> _lines(ApiClient api, [int offset = 0]) async => ((await api.getJson('/activity/', {
        'day': isoDate(_day),
        'limit': '$_page',
        if (offset > 0) 'offset': '$offset',
        'user_id': ?_person,
        if (_find.isNotEmpty) 'q': _find,
      })) as List)
          .cast<Map>();

  Future<_Data> _load(ApiClient api) async {
    final lines = [...await _lines(api)];
    // the names are a convenience: the log shows without them
    Future<List> soft(String path) async {
      try {
        return (await api.getJson(path)) as List;
      } on ApiException {
        return const [];
      }
    }

    final users = await soft('/auth/');
    final names = {
      for (final u in users.cast<Map>()) '${u['id']}': '${u['full_name'] ?? u['username']}',
    };
    return _Data(lines, names, await soft('/plant-units/'), lines.length >= _page);
  }

  Future<void> _older(_Data d) async {
    final api = AppScope.of(context).session.api;
    setState(() => _busy = true);
    await guard(context, () async {
      final more = await _lines(api, d.lines.length);
      d.lines.addAll(more);
      d.more = more.length >= _page;
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context, initialDate: _day, firstDate: now.subtract(const Duration(days: 90)), lastDate: now);
    if (d != null) setState(() => _day = d);
  }

  String _who(_Data d, Map x) => d.names['${x['user_id']}'] ?? '${x['who'] ?? ''}';

  String _where(_Data d, Map x) {
    var where = '';
    for (final p in d.places) {
      if (p['id'] == x['place_id']) where = '${p['name'] ?? ''}';
    }
    if (x['latitude'] != null) {
      where = '$where (${numOf(x['latitude']).toStringAsFixed(4)}, ${numOf(x['longitude']).toStringAsFixed(4)})'.trim();
    }
    return where;
  }

  /// Everything kept about one line.
  void _details(_Data d, Map x) {
    final rows = [
      ('Time'.tr, activityTime(x['at'])),
      ('Who'.tr, _who(d, x)),
      ('What'.tr, '${x['action']}'),
      ('Result'.tr, resultText(numOf(x['status']).toInt())),
      ('Device'.tr, '${x['device_name'] ?? ''}'),
      ('Place'.tr, _where(d, x)),
      ('Address'.tr, '${x['ip'] ?? ''}'),
      ('Request'.tr, '${x['method']} ${x['path']}'),
      ('On'.tr, '${x['target'] ?? ''}'),
      ('Sent'.tr, sentText(x['details'])),
    ];
    infoSheet(context, 'Activity line'.tr, [
      for (final r in rows)
        if (r.$2.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [hint(r.$1), SelectableText(r.$2)]),
          ),
    ]);
  }

  Widget _row(_Data d, Map x) {
    final status = numOf(x['status']).toInt();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RowCard(
        title: '${x['action']}',
        lines: [
          '${activityTime(x['at'])}  ·  ${_who(d, x)}',
          [x['device_name'], _where(d, x)].where((v) => '${v ?? ''}'.isNotEmpty).join('  ·  '),
        ],
        trailing: status < 400
            ? null
            : Text(resultText(status), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: badRed)),
        onTap: () => _details(d, x),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Activity'.tr,
        body: Loader<_Data>(
          key: ValueKey('${isoDate(_day)}|$_person|$_find'),
          load: _load,
          builder: (c, d, reload) => ListView(padding: const EdgeInsets.all(16), children: [
            OutlinedButton.icon(onPressed: _pickDay, icon: const Icon(Icons.calendar_today, size: 18), label: Text(niceDate(_day))),
            gap(),
            if (d.names.isNotEmpty) ...[
              DropdownButtonFormField<String?>(
                initialValue: d.names.containsKey(_person) ? _person : null,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Person'.tr),
                items: [
                  DropdownMenuItem(value: null, child: Text('Everyone'.tr)),
                  for (final e in d.names.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _person = v),
              ),
              gap(),
            ],
            TextFormField(
              initialValue: _find,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(labelText: 'Find: sale, delete, a name or a device'.tr, prefixIcon: Icon(Icons.search)),
              onFieldSubmitted: (v) => setState(() => _find = v.trim()),
            ),
            gap(),
            hint('{0} line(s){1}  ·  the last 90 days are shown'.trf([d.lines.length, d.more ? ': the newest first, there are older ones'.tr : ''])),
            gap(),
            for (final x in d.lines) _row(d, x),
            if (d.more) OutlinedButton(onPressed: _busy ? null : () => _older(d), child: Text('Load older lines'.tr)),
          ]),
        ),
      );
}

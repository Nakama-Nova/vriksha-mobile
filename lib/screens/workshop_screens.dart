import 'package:flutter/material.dart';

import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../lang.dart';

/// Production: what the workshop is making. Start a job, finish it with the number made, or cancel it.
class ProductionScreen extends StatefulWidget {
  const ProductionScreen({super.key});
  @override
  State<ProductionScreen> createState() => _ProductionScreenState();
}

class _ProductionScreenState extends State<ProductionScreen> {
  int _gen = 0;

  static String _status(Object? s) => switch ('$s') {
        'pending' => 'Not started'.tr,
        'in_progress' => 'Being made'.tr,
        'completed' => 'Finished'.tr,
        'cancelled' => 'Cancelled'.tr,
        _ => '$s',
      };

  Future<void> _new() async {
    final api = AppScope.of(context).session.api;
    List items = [];
    if (!await guard(context, () async => items = await api.allItems()) || !mounted) return;
    final v = await showForm(context, 'New job'.tr, [
      F('item_id', 'Product'.tr, kind: K.choice, choices: [('(something made to order)'.tr, null), for (final i in items) ('${i['name']}', i['id'])]),
      F('custom_desc', 'Or describe it'.tr, hint: 'e.g. Door with Ganesha, 6 ft'.tr),
      F('target_quantity', 'How many'.tr, kind: K.number, required: true, initial: 1),
      F('expected_by', 'Needed by'.tr, kind: K.optDate),
      F('notes', 'Note'.tr),
    ], check: (v) => v['item_id'] == null && '${v['custom_desc'] ?? ''}'.trim().isEmpty ? 'Choose a product or describe it.'.tr : null);
    if (v == null || !mounted) return;
    if (await guard(context, () async => api.postJson('/production/jobs', {
          'item_id': v['item_id'],
          'custom_desc': v['custom_desc'],
          'target_quantity': numOf(v['target_quantity']).toInt(),
          'expected_by': v['expected_by'],
          'notes': v['notes'],
        }), done: 'Job added'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _act(Map j, String what) async {
    final api = AppScope.of(context).session.api;
    final id = j['id'];
    Future<Object?> Function()? call;
    if (what == 'start') {
      call = () => api.patchJson('/production/jobs/$id/start');
    } else if (what == 'complete') {
      final v = await showForm(context, 'Finish {0}'.trf([j['job_number']]), [
        F('n', 'How many were made'.tr, kind: K.number, required: true, initial: j['target_quantity']),
      ], about: 'This adds them to stock.'.tr);
      if (v == null || !mounted) return;
      call = () => api.patchJson('/production/jobs/$id/complete', {'produced_quantity': numOf(v['n']).toInt()});
    } else {
      final why = await askWhy(context, 'Cancel this job?'.tr, 'Why is it cancelled?'.tr);
      if (why == null || !mounted) return;
      call = () => api.postJson('/production/jobs/$id/cancel', {'reason': why});
    }
    if (await guard(context, () async => call!(), done: 'Saved'.tr)) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    return Screen(
      title: 'Production'.tr,
      fab: s.can('production:job:create') ? addFab('New job'.tr, _new) : null,
      body: Loader<List>(
        key: ValueKey(_gen),
        load: (api) async => (await api.getJson('/production/jobs', {'limit': '100'}) as List?) ?? [],
        builder: (c, jobs, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          hint('What the workshop is making. Finishing a job adds the pieces to stock.'.tr),
          gap(12),
          if (jobs.isEmpty) hint('No jobs yet.'.tr),
          for (final j in jobs.cast<Map>())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: '${j['job_number']} · ${j['item_name'] ?? j['custom_desc'] ?? ''}',
                lines: [
                  '${numOf(j['produced_quantity']).toInt()} / ${j['target_quantity']}${j['expected_by'] != null ? ' · ${'needed by {0}'.trf([showDate(j['expected_by'])])}' : ''}',
                ],
                trailing: StatusChip(_status(j['status']), switch ('${j['status']}') {
                  'completed' => okGreen,
                  'cancelled' => badRed,
                  _ => brandGold,
                }),
                onTap: () => actionSheet(context, '${j['job_number']}', [
                  if (j['status'] == 'pending' && s.can('production:job:run')) ('Start'.tr, () => _act(j, 'start')),
                  if (j['status'] == 'in_progress' && s.can('production:job:run')) ('Finish'.tr, () => _act(j, 'complete')),
                  if ((j['status'] == 'pending' || j['status'] == 'in_progress') && s.can('production:job:cancel'))
                    ('Cancel this job'.tr, () => _act(j, 'cancel')),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The owner's backup to Google Drive: when it last ran, and Back up now.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  int _gen = 0;

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Backup'.tr,
        body: Loader<Map>(
          key: ValueKey(_gen),
          load: (api) async => (await api.getJson('/backup/status') as Map?) ?? {},
          builder: (c, st, reload) {
            final good = st['last_good'] as Map?;
            final warn = st['warning'];
            return ListView(padding: const EdgeInsets.all(16), children: [
              WarmCard(
                  child: Column(children: [
                kv('Last good backup'.tr, good == null ? 'Never'.tr : '${showDate(good['finished_at'])} ${showTime(good['finished_at'])}'),
                if (good != null) kv('Files saved'.tr, '${good['files_count']}'),
                kv('Next one'.tr, st['next_at'] == null ? '-' : '${showDate(st['next_at'])} ${showTime(st['next_at'])}'),
                if (st['pending'] == true) kv('Now'.tr, 'Waiting to start'.tr, color: brandGold),
              ])),
              if (warn != null && '$warn'.isNotEmpty) ...[gap(12), Text('$warn', style: const TextStyle(color: badRed))],
              gap(16),
              if (AppScope.of(context).session.can('system:backup:run'))
                FilledButton(
                  onPressed: st['pending'] == true
                      ? null
                      : () async {
                          final api = AppScope.of(context).session.api;
                          if (await guard(context, () async => api.postJson('/backup/request'),
                              done: 'The server will back up within a few minutes'.tr)) {
                            setState(() => _gen++);
                          }
                        },
                  child: Text('Back up now'.tr),
                ),
            ]);
          },
        ),
      );
}

/// Shifts (start and end time, grace, weekly off) and paid or unpaid holidays.
class ShiftsScreen extends StatefulWidget {
  const ShiftsScreen({super.key});
  @override
  State<ShiftsScreen> createState() => _ShiftsScreenState();
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class _ShiftsScreenState extends State<ShiftsScreen> {
  int _gen = 0;

  Future<void> _shift([Map? s]) async {
    final api = AppScope.of(context).session.api;
    final v = await showForm(context, s == null ? 'New shift'.tr : 'Edit shift'.tr, [
      F('name', 'Name'.tr, required: true, initial: s?['name']),
      F('start_time', 'Starts (HH:MM)'.tr, required: true, initial: '${s?['start_time'] ?? '09:00'}'.substring(0, 5)),
      F('end_time', 'Ends (HH:MM)'.tr, required: true, initial: '${s?['end_time'] ?? '18:00'}'.substring(0, 5)),
      F('grace_minutes', 'Minutes late allowed'.tr, kind: K.number, initial: s?['grace_minutes'] ?? 10),
      F('weekly_off', 'Weekly off (numbers, Monday is 0)'.tr, hint: 'e.g. 6 for Sunday'.tr, initial: ((s?['weekly_off'] as List?) ?? const []).join(',')),
    ], check: (v) {
      final ok = RegExp(r'^\d{2}:\d{2}$');
      if (!ok.hasMatch('${v['start_time']}') || !ok.hasMatch('${v['end_time']}')) return 'Write the times like 09:00.'.tr;
      return null;
    });
    if (v == null || !mounted) return;
    final body = {
      'name': v['name'],
      'start_time': '${v['start_time']}:00',
      'end_time': '${v['end_time']}:00',
      'grace_minutes': numOf(v['grace_minutes']).toInt(),
      'weekly_off': [
        for (final t in '${v['weekly_off'] ?? ''}'.split(',')) if (int.tryParse(t.trim()) != null) int.parse(t.trim())
      ],
    };
    if (await guard(context, () async => s == null ? api.postJson('/shifts', body) : api.putJson('/shifts/${s['id']}', body))) {
      setState(() => _gen++);
    }
  }

  Future<void> _holiday() async {
    final api = AppScope.of(context).session.api;
    final v = await showForm(context, 'New holiday'.tr, [
      F('date', 'Date'.tr, kind: K.date, required: true),
      F('name', 'Name'.tr, required: true),
      F('paid', 'Paid holiday'.tr, kind: K.flag, initial: true),
    ]);
    if (v == null || !mounted) return;
    if (await guard(context, () async => api.postJson('/holidays', {'date': v['date'], 'name': v['name'], 'paid': v['paid'] == true}))) {
      setState(() => _gen++);
    }
  }

  Future<void> _remove(String path) async {
    if (!await confirm(context, 'Remove it?'.tr, 'This cannot be undone.'.tr) || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.deleteJson(path))) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    return Screen(
      title: 'Shifts and holidays'.tr,
      body: Loader<(List, List)>(
        key: ValueKey(_gen),
        load: (api) async => (
          (await api.getJson('/shifts') as List?) ?? [],
          (await api.getJson('/holidays', {'year': '${DateTime.now().year}'}) as List?) ?? []
        ),
        builder: (c, d, reload) => ListView(padding: const EdgeInsets.all(16), children: [
          heading('Shifts'.tr),
          if (s.can('shifts:shift:manage')) FilledButton(onPressed: _shift, child: Text('New shift'.tr)),
          gap(8),
          for (final x in d.$1.cast<Map>())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: '${x['name']}',
                lines: [
                  '${'${x['start_time']}'.substring(0, 5)} - ${'${x['end_time']}'.substring(0, 5)} · ${'{0} min late allowed'.trf([x['grace_minutes']])}',
                  'Off: {0}'.trf([[for (final n in (x['weekly_off'] as List? ?? const [])) _days[(n as int) % 7].tr].join(', ')]),
                ],
                onTap: s.can('shifts:shift:manage')
                    ? () => actionSheet(context, '${x['name']}', [
                          ('Edit'.tr, () => _shift(x)),
                          ('Remove'.tr, () => _remove('/shifts/${x['id']}')),
                        ])
                    : null,
              ),
            ),
          heading('Holidays {0}'.trf([DateTime.now().year])),
          if (s.can('holidays:holiday:manage')) FilledButton(onPressed: _holiday, child: Text('New holiday'.tr)),
          gap(8),
          if (d.$2.isEmpty) hint('No holidays entered.'.tr),
          for (final h in d.$2.cast<Map>())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: '${h['name']}',
                lines: [showDate(h['date']), h['paid'] == true ? 'Paid'.tr : 'Unpaid'.tr],
                onTap: s.can('holidays:holiday:manage') ? () => _remove('/holidays/${h['id']}') : null,
              ),
            ),
        ]),
      ),
    );
  }
}

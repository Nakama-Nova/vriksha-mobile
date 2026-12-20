import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../widgets.dart';
import '../location.dart';
import '../theme.dart';
import '../lang.dart';

/// A person's cards and chips: the QR card and RFID chips they sign in to a reader with.
class CredentialsPage extends StatefulWidget {
  const CredentialsPage({super.key, required this.user});
  final Map user;
  @override
  State<CredentialsPage> createState() => _CredentialsPageState();
}

class _CredentialsPageState extends State<CredentialsPage> {
  int _gen = 0;
  String get _id => '${widget.user['id']}';

  Future<void> _add() async {
    final v = await showForm(context, 'Link a chip'.tr, [
      F('uid', 'Number on the chip'.tr, required: true, hint: 'as the reader shows it'.tr),
      F('label', 'Name for it'.tr, hint: 'e.g. blue card'.tr),
    ]);
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.postJson('/people/users/$_id/credentials/rfid', {'uid': v['uid'], 'label': v['label']}), done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _revoke(Map c) async {
    if (!await confirm(context, 'Cancel this card or chip?'.tr, 'It stops working at the readers.'.tr, ok: 'Cancel it'.tr) || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.deleteJson('/people/users/$_id/credentials/${c['id']}'))) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Cards of {0}'.trf([widget.user['username']]),
        fab: addFab('Link a chip'.tr, _add),
        body: Loader<List>(
          key: ValueKey(_gen),
          load: (api) async => (await api.getJson('/people/users/$_id/credentials') as List?) ?? [],
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            hint('The card QR itself is printed from the ID card. A lost card or chip can be cancelled here.'.tr),
            gap(),
            if (rows.isEmpty) hint('No cards or chips yet.'.tr),
            for (final x in rows.cast<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${x['kind'] == 'rfid' ? 'Chip'.tr : 'Card QR'.tr}${x['label'] == null ? '' : ' · ${x['label']}'}',
                  lines: [showDate(x['created_at']), if (x['revoked_at'] != null) 'Cancelled {0}'.trf([showDate(x['revoked_at'])])],
                  trailing: x['revoked_at'] == null
                      ? TextButton(onPressed: () => _revoke(x), child: Text('Cancel'.tr))
                      : StatusChip('Cancelled'.tr, textMuted),
                ),
              ),
          ]),
        ),
      );
}

/// Who reports to whom.
class TeamTreePage extends StatelessWidget {
  const TeamTreePage({super.key});

  List<Widget> _nodes(List nodes, int depth) => [
        for (final n in nodes.cast<Map>()) ...[
          Padding(
            padding: EdgeInsets.only(left: depth * 18.0, bottom: 6),
            child: RowCard(title: '${n['full_name'] ?? n['username']}', lines: ['${n['username']} · ${n['role']}']),
          ),
          ..._nodes((n['reports'] as List?) ?? const [], depth + 1),
        ],
      ];

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Who reports to whom'.tr,
        body: Loader<List>(
          load: (api) async => (await api.getJson('/team/tree') as List?) ?? [],
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.all(16), children: _nodes(rows, 0)),
        ),
      );
}

/// The computers and phones seen so far: give each a name and the place it sits at.
class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key});
  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  int _gen = 0;

  Future<void> _name(Map d, List places) async {
    final v = await showForm(context, 'Name this device'.tr, [
      F('name', 'Name'.tr, initial: d['name']),
      F('place_id', 'Sits at'.tr, kind: K.choice, initial: d['place_id'], choices: [
        ('(none)'.tr, null),
        for (final p in places.cast<Map>()) ('${p['name']}', p['id']),
      ]),
    ]);
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.putJson('/activity/devices/${d['device_id']}', {'name': v['name'], 'place_id': v['place_id']}), done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final can = AppScope.of(context).session.can('activity:device:write');
    return Screen(
      title: 'Computers and phones'.tr,
      body: Loader<(List, List)>(
        key: ValueKey(_gen),
        load: (api) async {
          List places = [];
          try {
            places = (await api.getJson('/plant-units/') as List?) ?? [];
          } catch (_) {}
          return ((await api.getJson('/activity/devices') as List?) ?? [], places);
        },
        builder: (c, d, reload) => ListView(padding: const EdgeInsets.all(16), children: [
          if (d.$1.isEmpty) hint('None seen yet.'.tr),
          for (final x in d.$1.cast<Map>())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: '${x['name'] ?? x['device_id']}',
                lines: [
                  [for (final p in d.$2.cast<Map>()) if (p['id'] == x['place_id']) '${p['name']}'].firstOrNull ?? 'No place'.tr,
                  'Last seen {0}'.trf([showDate(x['last_seen'])]),
                ],
                onTap: can ? () => _name(x, d.$2) : null,
              ),
            ),
        ]),
      ),
    );
  }
}

/// Which place does the phone's position count as? For checking a drawn outline.
Future<void> whereAmI(BuildContext c) async {
  final api = AppScope.of(c).session.api;
  try {
    final fix = await currentFix();
    final r = await api.getJson('/plant-units/locate', {'latitude': '${fix.latitude}', 'longitude': '${fix.longitude}'}) as Map;
    if (c.mounted) {
      await infoSheet(c, 'Where am I?'.tr, [
        Text(r['plant_unit_id'] == null
            ? 'This spot is off site: it is outside every place.'.tr
            : 'This spot counts as {0}.'.trf([r['name']])),
      ]);
    }
  } on LocationProblem catch (e) {
    if (c.mounted) snack(c, e.message);
  } on ApiException catch (e) {
    if (c.mounted) snack(c, e.message);
  }
}

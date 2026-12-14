import 'package:flutter/material.dart';

import '../kit.dart';
import '../lang.dart';

/// Roles a person holds on top of their main one, each everywhere or at one place (the
/// desktop's "Extra roles"). Every change saves the whole list.
class ExtraRolesPage extends StatefulWidget {
  const ExtraRolesPage({super.key, required this.user, required this.roles});
  final Map user;
  final List<(String, Object?)> roles;
  @override
  State<ExtraRolesPage> createState() => _ExtraRolesPageState();
}

class _ExtraRolesPageState extends State<ExtraRolesPage> {
  int _gen = 0;

  String get _path => '/iam/users/${widget.user['id']}/roles';

  Future<void> _put(List<Map> held) async {
    final api = AppScope.of(context).session.api;
    final body = [for (final h in held) {'role_key': h['role_key'], 'plant_unit_id': h['plant_unit_id']}];
    if (await guard(context, () async => await api.putJson(_path, body), done: 'Saved'.tr) && mounted) setState(() => _gen++);
  }

  Future<void> _add(List<Map> held, List<Map> places) async {
    final v = await showForm(context, 'Add a role'.tr, [
      F('role_key', 'Role'.tr, kind: K.choice, choices: widget.roles, required: true),
      F('plant_unit_id', 'Where'.tr, kind: K.choice, choices: [
        ('Everywhere'.tr, null),
        for (final p in places) ('${p['name']}', p['id']),
      ]),
    ]);
    if (v != null && mounted) await _put([...held, v]);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Extra roles: {0}'.trf([widget.user['full_name'] ?? widget.user['username']]),
        body: Loader<(List<Map>, List<Map>)>(
          key: ValueKey(_gen),
          load: (api) async => (
            ((await api.getJson(_path) as Map)['roles'] as List).cast<Map>(),
            (await api.getJson('/plant-units/') as List).cast<Map>(),
          ),
          builder: (c, data, reload) {
            final (held, places) = data;
            final roleNames = {for (final r in widget.roles) r.$2: r.$1};
            final placeNames = {for (final p in places) p['id']: p['name']};
            return ListView(padding: const EdgeInsets.all(16), children: [
              hint('Roles given here add to their main role.'.tr),
              gap(),
              FilledButton(onPressed: () => _add(held, places), child: Text('Add a role'.tr)),
              gap(),
              if (held.isEmpty) hint('No extra roles.'.tr),
              for (final h in held)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: '${roleNames[h['role_key']] ?? h['role_key']}',
                    lines: [h['plant_unit_id'] == null ? 'Everywhere'.tr : '${placeNames[h['plant_unit_id']] ?? 'One place'.tr}'],
                    trailing: TextButton(
                        onPressed: () => _put([for (final x in held) if (!identical(x, h)) x]), child: Text('Remove'.tr)),
                  ),
                ),
            ]);
          },
        ),
      );
}

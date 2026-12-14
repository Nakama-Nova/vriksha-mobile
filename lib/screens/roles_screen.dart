import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../permissions.dart';
import '../lang.dart';

/// Who may do what: the desktop's Roles screen. A role is a name plus the actions ticked for
/// it. The server refuses to give a role more than the person changing it holds, and says so.

/// Known actions grouped by their first part ("payroll:payment:create" is under "payroll").
Map<String, List<Map>> groupActions(Iterable<Map> actions) {
  final groups = <String, List<Map>>{};
  for (final a in actions) {
    (groups['${a['action']}'.split(':').first] ??= []).add(a);
  }
  return {for (final k in groups.keys.toList()..sort()) k: groups[k]!};
}

/// Which of the known actions a policy document allows (its wildcards expanded).
Set<String> allowedIn(Map? document, Iterable<String> known) {
  final patterns = [
    for (final s in (document?['statements'] as List? ?? const []))
      if (s['effect'] == 'Allow') for (final a in s['actions'] as List) '$a',
  ];
  return {for (final a in known) if (permits(patterns, a)) a};
}

Map<String, Object?> _policy(String name, Set<String> actions) => {
      'name': name,
      'document': {
        'version': 1,
        'statements': [
          {'effect': 'Allow', 'actions': actions.toList()..sort(), 'resources': ['*']}
        ],
      },
    };

class RolesScreen extends StatefulWidget {
  const RolesScreen({super.key});
  @override
  State<RolesScreen> createState() => _RolesScreenState();
}

class _RolesScreenState extends State<RolesScreen> {
  int _gen = 0;

  Future<void> _open(List<Map> actions, Map<String, Map> policies, [Map? role]) async {
    await pushScoped<void>(context, _RolePage(actions: actions, policies: policies, role: role));
    if (mounted) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Roles'.tr,
        body: Loader<(List<Map>, List<Map>, Map<String, Map>)>(
          key: ValueKey(_gen),
          load: (api) async => (
            (await api.getJson('/iam/roles') as List).cast<Map>(),
            (await api.getJson('/iam/actions') as List).cast<Map>(),
            {for (final p in (await api.getJson('/iam/policies') as List).cast<Map>()) '${p['id']}': p},
          ),
          builder: (c, data, reload) {
            final (roles, actions, policies) = data;
            return ListView(padding: const EdgeInsets.all(16), children: [
              hint('A role is a name plus the things it may do. Give someone a role on the Staff screen.'.tr),
              gap(),
              if (AppScope.of(c).session.can('iam:role:write'))
                FilledButton(onPressed: () => _open(actions, policies), child: Text('New role'.tr)),
              gap(),
              for (final r in roles)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: '${r['label']}',
                    lines: [r['is_system'] == true ? 'Built-in'.tr : 'Custom'.tr, '${r['description'] ?? ''}'],
                    onTap: () => _open(actions, policies, r),
                  ),
                ),
            ]);
          },
        ),
      );
}

class _RolePage extends StatefulWidget {
  const _RolePage({required this.actions, required this.policies, this.role});
  final List<Map> actions;
  final Map<String, Map> policies;
  final Map? role;
  @override
  State<_RolePage> createState() => _RolePageState();
}

class _RolePageState extends State<_RolePage> {
  late final _ids = [for (final i in widget.role?['policy_ids'] as List? ?? const []) '$i'];
  late final _ticked = <String>{
    for (final i in _ids)
      ...allowedIn(widget.policies[i]?['document'] as Map?, [for (final a in widget.actions) '${a['action']}']),
  };
  late final _label = TextEditingController(text: '${widget.role?['label'] ?? ''}');
  late final _note = TextEditingController(text: '${widget.role?['description'] ?? ''}');

  @override
  void dispose() {
    _label.dispose();
    _note.dispose();
    super.dispose();
  }

  String _readOnly(bool mayWrite) {
    if (widget.role?['key'] == 'owner') return 'The owner role holds everything and cannot be changed.'.tr;
    if (!mayWrite) return 'You may look at roles but not change them.'.tr;
    if (_ids.length > 1) return 'This role is built from several policies, so it cannot be changed here.'.tr;
    return '';
  }

  Future<void> _save() async {
    final label = _label.text.trim();
    if (label.isEmpty) return snack(context, 'Give the role a name.'.tr);
    if (_ticked.isEmpty) return snack(context, 'Tick at least one thing this role may do.'.tr);
    final api = AppScope.of(context).session.api;
    final ok = await guard(context, () async {
      var ids = _ids;
      if (ids.isEmpty) {
        final made = await api.postJson('/iam/policies', _policy('$label permissions', _ticked)) as Map;
        ids = ['${made['id']}'];
      } else {
        await api.putJson('/iam/policies/${ids.first}', _policy('${widget.policies[ids.first]!['name']}', _ticked));
      }
      final body = {'label': label, 'description': _note.text.trim().isEmpty ? null : _note.text.trim(), 'policy_ids': ids};
      widget.role == null ? await api.postJson('/iam/roles', body) : await api.putJson('/iam/roles/${widget.role!['id']}', body);
    }, done: 'Saved'.tr);
    if (ok && mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete role'.tr, 'Delete the role {0}? Roles people still hold cannot be deleted.'.trf([widget.role!['label']]),
            ok: 'Delete'.tr) ||
        !mounted) {
      return;
    }
    final ApiClient api = AppScope.of(context).session.api;
    if (await guard(context, () async => await api.deleteJson('/iam/roles/${widget.role!['id']}'), done: 'Deleted'.tr) && mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mayWrite = AppScope.of(context).session.can('iam:role:write');
    final why = _readOnly(mayWrite);
    return Screen(
      title: widget.role == null ? 'New role'.tr : '${widget.role!['label']}',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (why.isNotEmpty) hint(why),
        TextField(controller: _label, enabled: why.isEmpty, decoration: InputDecoration(labelText: 'Name'.tr)),
        gap(),
        TextField(controller: _note, enabled: why.isEmpty, decoration: InputDecoration(labelText: 'Note'.tr)),
        heading('What this role may do'.tr),
        for (final g in groupActions(widget.actions).entries)
          ExpansionTile(
            title: Text('${g.key.replaceAll('_', ' ')}  (${g.value.where((a) => _ticked.contains(a['action'])).length}/${g.value.length})'),
            children: [
              for (final a in g.value)
                CheckboxListTile(
                  value: _ticked.contains(a['action']),
                  title: Text('${a['description']}'),
                  subtitle: Text('${a['action']}'),
                  onChanged: why.isEmpty
                      ? (v) => setState(() => v == true ? _ticked.add('${a['action']}') : _ticked.remove(a['action']))
                      : null,
                ),
            ],
          ),
        gap(),
        if (why.isEmpty) FilledButton(onPressed: _save, child: Text('Save'.tr)),
        if (mayWrite && widget.role != null && widget.role!['is_system'] != true)
          OutlinedButton(onPressed: _delete, child: Text('Delete role'.tr)),
      ]),
    );
  }
}

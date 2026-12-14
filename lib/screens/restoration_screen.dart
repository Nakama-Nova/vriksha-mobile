import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'designs_screen.dart' show fileKindWords, fileSize;
import 'letters_screen.dart' show issueLetter;
import '../lang.dart';

// The stages and wording are the desktop's (services/restoration_service.py).
List<(String, String)> get _stages => <(String, String)>[
  ('Planned'.tr, 'planned'),
  ('Capturing'.tr, 'capturing'),
  ('Building 3D model'.tr, 'processing'),
  ('Ready to review'.tr, 'review'),
  ('Carving'.tr, 'carving'),
  ('Finishing'.tr, 'finishing'),
  ('Painting'.tr, 'painting'),
  ('Restored'.tr, 'restored'),
  ('On hold'.tr, 'on_hold'),
  ('Cancelled'.tr, 'cancelled'),
];
const _kindStages = {
  'temple': ['planned', 'capturing', 'processing', 'review', 'carving', 'restored', 'on_hold', 'cancelled'],
  'finishing': ['planned', 'finishing', 'painting', 'restored', 'on_hold', 'cancelled'],
};
List<(String, Object?)> get projectKinds => <(String, Object?)>[
  ('Temple restoration'.tr, 'temple'),
  ('Bought piece: finishing and painting'.tr, 'finishing'),
];
Map<String, String> get _scanWords => {
  'created': 'Uploading'.tr,
  'uploaded': 'Waiting for the workshop PC'.tr,
  'processing': 'Building 3D model'.tr,
  'done': 'Done'.tr,
  'failed': 'Failed'.tr,
  'cancelled': 'Cancelled'.tr,
};
Map<String, String> get _shapeWords => {'relief': 'Flat carving'.tr, 'full': '3D object'.tr};

/// The stage in words; the last stage of a bought piece is "Ready to sell".
String stageWord(Object? status, [Object? kind = 'temple']) {
  if (kind == 'finishing' && status == 'restored') return 'Ready to sell'.tr;
  if (kind == 'finishing' && status == 'planned') return 'Bought'.tr;
  return _stages.where((s) => s.$2 == status).map((s) => s.$1).firstOrNull ?? '$status';
}

List<(String, Object?)> stagesFor(Object? kind) =>
    [for (final s in _kindStages['$kind'] ?? _kindStages['temple']!) (stageWord(s, kind), s)];

/// Temple restorations (and bought pieces to be finished and painted): the owner and
/// artisans keep a record of each project, where the work stands, its scans and 3D files.
/// Adding photos or a video is done from 3D Lab, New scan.
class RestorationScreen extends StatefulWidget {
  const RestorationScreen({super.key});
  @override
  State<RestorationScreen> createState() => _RestorationScreenState();
}

class _RestorationScreenState extends State<RestorationScreen> {
  String? _status;
  int _gen = 0;

  Future<void> _new() async {
    final api = AppScope.of(context).session.api;
    List team = [], sculptures = [], suppliers = [];
    try {
      team = await api.getJson('/restorations/team') as List;
      sculptures = [for (final i in await api.allItems()) if (i['item_type'] == 'sculpture') i];
      suppliers = await api.getJson('/suppliers/') as List;
    } on ApiException catch (e) {
      if (e.status == 401) return;
      // the form still works for a temple restoration without the lists
    }
    if (!mounted) return;
    if (await saveProject(context, team: team, sculptures: sculptures, suppliers: suppliers)) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Restoration'.tr,
        fab: addFab('New restoration'.tr, _new),
        body: Loader<List>(
          key: ValueKey('$_gen$_status'),
          load: (api) async => await api.getJson('/restorations', {'status': ?_status}) as List,
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            DropdownButtonFormField<String?>(
              initialValue: _status,
              isExpanded: true,
              decoration: InputDecoration(labelText: 'Show'.tr),
              items: [
                DropdownMenuItem(value: null, child: Text('All projects'.tr)),
                for (final (label, value) in _stages) DropdownMenuItem(value: value, child: Text(label)),
              ],
              onChanged: (v) => setState(() => _status = v),
            ),
            gap(12),
            if (rows.isEmpty) hint('No projects here.'.tr),
            for (final p in rows.cast<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${p['title']}',
                  lines: [
                    '${p['temple_name'] ?? (p['item_id'] != null ? '${p['item_sku'] ?? ''}  ${p['item_name'] ?? ''}'.trim() : '')}',
                    '${p['piece'] ?? ''}',
                    '{0}{1} scans · {2} files'.trf([p['lead_artisan_name'] != null ? 'Lead: {0} · '.trf([p['lead_artisan_name']]) : '', p['scan_count'], p['file_count']]),
                  ],
                  trailing: Text(stageWord(p['status'], p['kind'] ?? 'temple'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: brandBrown)),
                  onTap: () async {
                    await pushScoped<void>(context, ProjectPage(projectId: '${p['id']}'));
                    if (mounted) setState(() => _gen++);
                  },
                ),
              ),
          ]),
        ),
      );
}

/// A temple restoration, or a piece bought from another artisan that is to be finished and
/// painted. Returns true when it was saved.
Future<bool> saveProject(BuildContext context,
    {required List team, required List sculptures, required List suppliers, Map? project}) async {
  final editing = project != null;
  final api = AppScope.of(context).session.api;
  final v = await showForm(context, editing ? 'Edit project'.tr : 'New project'.tr, [
    if (!editing) F('kind', 'Kind'.tr, kind: K.choice, choices: projectKinds, initial: 'temple'), // a project never changes kind
    F('title', 'Title'.tr, required: true, initial: project?['title'], hint: 'e.g. Dwarapalaka, left door'.tr),
    if (project == null || project['kind'] != 'finishing') ...[
      F('temple_name', 'Temple (temple restoration)'.tr, initial: project?['temple_name'], hint: 'e.g. Veerabhadra Temple'.tr),
      F('location', 'Place'.tr, initial: project?['location'], hint: 'town or village'.tr),
    ],
    if (project == null || project['kind'] == 'finishing') ...[
      F('item_id', 'The piece (bought piece)'.tr, kind: K.choice, initial: project?['item_id'], choices: [
        ('Choose the piece…'.tr, null),
        for (final i in sculptures) ('${i['name']}  (${i['sku'] ?? ''})', '${i['id']}'),
      ]),
      F('supplier_id', 'Bought from (bought piece)'.tr, kind: K.choice, initial: project?['supplier_id'], choices: [
        ('Not recorded'.tr, null),
        for (final s in suppliers) ('${s['name']}', '${s['id']}'),
      ]),
    ],
    F('piece', 'Piece'.tr, initial: project?['piece'], hint: 'what the piece is'.tr),
    F('condition_notes', 'Condition / what needs doing'.tr, kind: K.multiline, initial: project?['condition_notes']),
    F('lead_artisan_id', 'Lead artisan'.tr, kind: K.choice, initial: project?['lead_artisan_id'], choices: [
      ('Not decided'.tr, null),
      for (final t in team) ('${t['name']}', '${t['id']}'),
    ]),
  ]);
  if (v == null || !context.mounted) return false;
  final finishing = (project != null ? project['kind'] : v['kind']) == 'finishing';
  final problem = finishing
      ? ((v['title'] == null || v['item_id'] == null) ? 'Enter a title and choose the piece being finished.'.tr : null)
      : ((v['title'] == null || v['temple_name'] == null) ? "Enter a title and the temple's name.".tr : null);
  if (problem != null) {
    snack(context, problem);
    return false;
  }
  final body = <String, Object?>{
    if (!editing) 'kind': v['kind'],
    'title': v['title'],
    'piece': v['piece'],
    'condition_notes': v['condition_notes'],
    'lead_artisan_id': v['lead_artisan_id'],
    if (finishing) ...{'item_id': v['item_id'], 'supplier_id': v['supplier_id']} else ...{'temple_name': v['temple_name'], 'location': v['location']},
  };
  return guard(context, () async => project != null ? api.patchJson('/restorations/${project['id']}', body) : api.postJson('/restorations', body),
      done: 'Saved'.tr);
}

/// One project: notes, stage, designs made from it, its scans and 3D files.
class ProjectPage extends StatefulWidget {
  const ProjectPage({super.key, required this.projectId});
  final String projectId;
  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  int _gen = 0;
  ApiClient get _api => AppScope.of(context).session.api;
  void _reload() => setState(() => _gen++);

  Future<void> _setStage(Map d, Object? status) async {
    if (status == d['status']) return;
    final api = _api;
    if (await guard(context, () async => api.patchJson('/restorations/${d['id']}', {'status': status}), done: 'Stage changed'.tr)) _reload();
  }

  Future<void> _edit(Map d) async {
    final api = _api;
    List team = [], sculptures = [], suppliers = [];
    try {
      team = await api.getJson('/restorations/team') as List;
      if (d['kind'] == 'finishing') {
        sculptures = [for (final i in await api.allItems()) if (i['item_type'] == 'sculpture') i];
        suppliers = await api.getJson('/suppliers/') as List;
      }
    } on ApiException catch (e) {
      if (e.status == 401) return;
    }
    if (!mounted) return;
    if (await saveProject(context, team: team, sculptures: sculptures, suppliers: suppliers, project: d)) _reload();
  }

  Future<void> _makeDesign(Map d) async {
    final v = await showForm(context, 'Make a design'.tr, [F('name', 'Name of the design'.tr, required: true, initial: d['title'])], ok: 'Save design'.tr);
    if (v == null || !mounted) return;
    final api = _api;
    Map? made;
    final ok = await guard(context,
        () async => made = await api.postJson('/designs', {'name': v['name'], 'restoration_id': d['id'], 'description': d['piece']}) as Map);
    if (ok && mounted) {
      snack(context, '{0} was saved as {1}. Find it under Designs.'.trf([made!['name'], made!['sku']]));
      _reload();
    }
  }

  Future<void> _cost(Map d) async {
    final api = _api;
    Map c;
    try {
      c = await api.getJson('/restorations/${d['id']}/cost') as Map;
    } on ApiException catch (e) {
      if (e.status != 401 && mounted) snack(context, e.message);
      return;
    }
    if (!mounted) return;
    await infoSheet(context, 'What {0} has cost'.trf([c['item_name'] ?? d['title']]), [
      kv('Bought for'.tr, rupees(c['purchase_price'])),
      kv('Labour paid'.tr, rupees(c['labour'])),
      kv('Paint and others'.tr, rupees(c['expenses'])),
      kv('Total so far'.tr, rupees(c['total'])),
      if (c['selling_price'] != null)
        hint('Priced at {0}: {1} {2} if sold'.trf([rupees(c['selling_price']), numOf(c['profit_if_sold']) >= 0 ? 'profit' : 'loss', rupees(numOf(c['profit_if_sold']).abs())]))
      else if (c['item_id'] == null)
        hint('This project is not tied to a piece, so only linked expenses are counted.'.tr),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    return Screen(
      title: 'Project'.tr,
      body: Loader<Map>(
        key: ValueKey(_gen),
        load: (api) async => await api.getJson('/restorations/${widget.projectId}') as Map,
        builder: (c, d, reload) {
          final kind = '${d['kind'] ?? 'temple'}';
          final finishing = kind == 'finishing';
          final head = finishing
              ? '${d['title']}  ·  ${d['item_name'] ?? ''} (${d['item_sku'] ?? ''})${d['supplier_name'] != null ? '  ·  bought from {0}'.trf([d['supplier_name']]) : ''}'
              : '${d['title']}  ·  ${d['temple_name'] ?? ''}${d['location'] != null ? ', ${d['location']}' : ''}';
          final designs = (d['designs'] as List?) ?? const [];
          final scans = (d['scans'] as List?) ?? const [];
          final files = (d['files'] as List?) ?? const [];
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(head, style: serif(22)),
            gap(6),
            Text('${d['condition_notes'] ?? (finishing ? 'No notes yet.'.tr : 'No condition notes yet.'.tr)}'),
            gap(6),
            Text(designs.isEmpty ? 'No design made from this yet.'.tr : 'Designs: {0}'.trf([designs.map((x) => '${x['sku']} ${x['name']}').join(',  ')]),
                style: const TextStyle(color: textMuted)),
            gap(12),
            DropdownButtonFormField<Object?>(
              initialValue: d['status'],
              isExpanded: true,
              decoration: InputDecoration(labelText: 'Stage'.tr),
              items: [for (final (label, value) in stagesFor(kind)) DropdownMenuItem(value: value, child: Text(label))],
              onChanged: (v) => _setStage(d, v),
            ),
            gap(10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(onPressed: () => _edit(d), child: Text('Edit'.tr)),
              OutlinedButton(onPressed: () => _makeDesign(d), child: Text('Make a design'.tr)),
              if (session.can('restoration:cost:read')) OutlinedButton(onPressed: () => _cost(d), child: Text('What it has cost'.tr)),
              if (session.can('letters:completion_certificate:issue') && kind == 'temple' && d['status'] == 'restored')
                OutlinedButton(onPressed: () => issueLetter(context, 'completion_certificate', restoration: d), child: Text('Certificate of completion'.tr)),
            ]),
            gap(6),
            hint('To add photos or a video, use 3D Lab, then New scan, and choose this project.'.tr),
            gap(12),
            heading('Scans'.tr),
            if (scans.isEmpty) hint('No scans yet.'.tr),
            for (final s in scans.cast<Map>())
              RowCard(
                title: '${_shapeWords['${(s['params'] as Map?)?['shape'] ?? 'full'}'] ?? '3D object'.tr}, ${s['source_kind'] == 'video' ? 'video'.tr : 'photos'.tr}',
                lines: [
                  showTime(s['created_at']),
                  '{0} files · {1}%'.trf([s['files'], s['progress']]),
                  '${s['error'] ?? s['note'] ?? ''}',
                ],
                trailing: Text(_scanWords['${s['status']}'] ?? '${s['status']}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: s['status'] == 'failed' ? badRed : brandBrown)),
              ),
            gap(12),
            heading('3D files and G-code'.tr),
            if (files.isEmpty) hint('No files yet.'.tr),
            for (final f in files.cast<Map>())
              RowCard(
                title: fileKindWords['${f['kind']}'] ?? '${f['kind']}',
                lines: ['${fileSize(f['size_bytes'])} · ${showDate(f['created_at'])}'],
              ),
            if (files.isNotEmpty) hint('Save these files from the desktop app.'.tr),
          ]);
        },
      ),
    );
  }
}

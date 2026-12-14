import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../kit.dart';
import '../lang.dart';

List<(String, Object?)> get _docKinds => <(String, Object?)>[('ID proof'.tr, 'id_proof'), ('Contract'.tr, 'contract'), ('Photo'.tr, 'photo'), ('Other'.tr, 'other')];
const _docTypes = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp', 'pdf': 'application/pdf'};
const maxDocBytes = 10 * 1024 * 1024;

/// The content type the server accepts for a file name; null if it would refuse it.
String? docType(String name) => _docTypes[name.split('.').last.toLowerCase()];

/// Why a file cannot be kept, in the desktop's words; null if it can.
String? checkDocument(String name, int size) {
  if (docType(name) == null) return 'Only photos (JPG, PNG, WebP) and PDF files can be kept.'.tr;
  if (size > maxDocBytes) return 'Files can be 10 MB at most.'.tr;
  return null;
}

String docKindWord(Object? kind) {
  for (final k in _docKinds) {
    if (k.$2 == kind) return k.$1;
  }
  return '${kind ?? ''}';
}

/// A person's papers (ID proof, contract, photo), kept privately on the server. From the
/// phone they are added as photos; PDFs are added on the desktop.
class DocumentsPage extends StatefulWidget {
  const DocumentsPage({super.key, required this.user});
  final Map user;
  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
  int _gen = 0;

  String get _base => '/people/users/${widget.user['id']}/documents';
  ApiClient get _api => AppScope.of(context).session.api;

  Future<void> _add() async {
    final v = await showForm(context, 'Add a document'.tr, [
      F('kind', 'What is it'.tr, kind: K.choice, choices: _docKinds, initial: 'id_proof'),
      F('source', 'Photo from'.tr, kind: K.choice, choices: [('Camera'.tr, 'camera'), ('Gallery'.tr, 'gallery')], initial: 'camera'),
    ], ok: 'Choose photo'.tr);
    if (v == null || !mounted) return;
    final api = _api;
    final x = await ImagePicker().pickImage(
        source: v['source'] == 'gallery' ? ImageSource.gallery : ImageSource.camera, imageQuality: 85, maxWidth: 2400);
    if (x == null || !mounted) return;
    final size = await x.length();
    if (!mounted) return;
    final problem = checkDocument(x.name, size);
    if (problem != null) return snack(context, problem);
    snack(context, 'Sending…'.tr);
    final ok = await guard(context, () async {
      final signed = await api.postJson('$_base/upload-url',
          {'kind': v['kind'], 'filename': x.name, 'content_type': docType(x.name), 'size': size}) as Map;
      await api.put(
          UploadTarget('', '${signed['upload_url']}', 'PUT', Map<String, String>.from(signed['headers'] as Map)),
          x.openRead().cast<List<int>>(),
          size,
          (_) {});
      await api.postJson('$_base/${signed['document_id']}/confirm');
    }, done: 'Document saved'.tr);
    if (ok && mounted) setState(() => _gen++);
  }

  /// The links stop working after a few minutes, so ask for a fresh one when it is tapped.
  Future<void> _view(Map doc) async {
    final api = _api;
    String? url;
    if (!await guard(context, () async {
          for (final d in (await api.getJson(_base) as List).cast<Map>()) {
            if (d['id'] == doc['id']) url = d['url'] as String?;
          }
        }) ||
        !mounted) {
      return;
    }
    final link = url;
    if (link == null || !await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication)) {
      if (mounted) snack(context, 'The document could not be opened.'.tr);
    }
  }

  Future<void> _remove(Map doc) async {
    if (!await confirm(context, 'Remove document?'.tr, '{0} will be deleted for good.'.trf([doc['filename']]), ok: 'Remove'.tr) || !mounted) {
      return;
    }
    final api = _api;
    if (await guard(context, () async => await api.deleteJson('$_base/${doc['id']}'), done: 'Removed'.tr) && mounted) {
      setState(() => _gen++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final write = AppScope.of(context).session.can('people:user:write_documents');
    return Screen(
      title: 'Documents'.tr,
      subtitle: '${widget.user['full_name'] ?? widget.user['username']}',
      fab: write ? addFab('Add document'.tr, _add) : null,
      body: Loader<List>(
        key: ValueKey(_gen),
        load: (api) async => await api.getJson(_base) as List,
        builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          if (rows.isEmpty) hint('No documents kept yet.'.tr),
          for (final d in rows.cast<Map>())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: docKindWord(d['kind']),
                lines: ['${d['filename']}', showDate(d['uploaded_at'])],
                onTap: () => actionSheet(context, docKindWord(d['kind']), [
                  ('Open'.tr, () => _view(d)),
                  if (write) ('Remove'.tr, () => _remove(d)),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

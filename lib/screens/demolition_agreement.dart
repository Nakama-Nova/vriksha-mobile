import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'documents_page.dart' show checkDocument, docType;
import '../lang.dart';

// Agreements with private parties for a demolition, and each person's own signature picture. A
// manager drafts; the owner reads, approves and signs; the printout is signed in ink by both
// sides and the signed copy is kept. As the desktop's ui/demolition_agreement.py.

const approveRight = 'demolition:agreement:approve';
const signatureRight = 'people:signature:write';
const _write = 'demolition:building:write';

Map<String, String> get agreementStatusWords => {
  'draft': 'Draft'.tr,
  'pending': "Waiting for the owner's approval".tr,
  'approved': 'Approved and signed by the owner. Print it for the other party'.tr,
  'signed': 'Signed by both sides'.tr,
  'cancelled': 'Cancelled'.tr,
};
String get _government => "Government work is signed on the department's own agreement or work order, so none is "
    'written here. Keep a photo of theirs under Pictures, as a paper or slip.'.tr;
String get _ink => 'A signature picture on a printout is not a legal e-signature. Print it, have both sides '
    'sign in ink with two witnesses on stamp paper, then upload the signed copy.'.tr;

String agreementStatus(Map a) {
  String day(Object? v) => '${v ?? ''}'.length > 10 ? '$v'.substring(0, 10) : '${v ?? ''}';
  return [
    '${a['number']}  ·  ${agreementStatusWords[a['status']] ?? a['status']}',
    if (a['return_note'] != null) 'Sent back: {0}'.trf([a['return_note']]),
    if (a['approved_by_name'] != null) 'Approved by {0} on {1}'.trf([a['approved_by_name'], day(a['approved_at'])]),
    if (a['signed_on'] != null) 'Both signed on {0}, {1} file(s) of the signed copy'.trf([a['signed_on'], (a['signed_files'] as List).length]),
    if (a['cancel_reason'] != null) 'Cancelled: {0}'.trf([a['cancel_reason']]),
  ].join('\n');
}

/// What may be done with the agreement shown ([a] is null when none is written yet).
Set<String> agreementActions(Map? a, {required bool write, required bool approve}) {
  final state = a?['status'];
  return {
    if (write && (state == null || state == 'cancelled')) 'start',
    if ((write && state == 'draft') || (approve && state == 'pending')) 'edit',
    if (write && !approve && state == 'draft') 'submit',
    if (approve && (state == 'draft' || state == 'pending')) 'approve',
    if (a != null) 'pdf',
    if (write && (state == 'approved' || state == 'signed')) 'upload',
    if ((a?['signed_files'] as List? ?? const []).isNotEmpty) 'signed',
    if (approve && state == 'approved') 'reopen',
    if (approve && (state == 'pending' || state == 'approved' || state == 'signed')) 'cancel',
    if (write && state == 'draft') 'delete',
  };
}

String? wordingProblem(String title, String body) {
  if (title.trim().length < 3) return 'Give it a heading.'.tr;
  final n = body.trim().length;
  return n < 20 || n > 20000 ? 'The wording must be between 20 and 20,000 letters.'.tr : null;
}

/// The signature picture, or null when none is uploaded yet.
Future<Uint8List?> mySignature(ApiClient api) async {
  try {
    return await api.getBytes('/demolition/my-signature');
  } on ApiException catch (e) {
    if (e.status == 404 && e.message.toLowerCase().contains('signature')) return null;
    rethrow;
  }
}

/// A photo from the camera or the gallery that the server will take, or null.
Future<XFile?> _pickPhoto(BuildContext c, ImageSource source) async {
  final file = await ImagePicker().pickImage(source: source, maxWidth: 2400, imageQuality: 90);
  if (file == null || !c.mounted) return null;
  final problem = (docType(file.name)?.startsWith('image/') ?? false)
      ? checkDocument(file.name, await file.length())
      : 'Only photos (JPG, PNG, WebP) can be added.'.tr;
  if (problem == null) return file;
  if (c.mounted) snack(c, problem);
  return null;
}

/// My own signature: see it, upload a picture of it, or remove it.
class SignatureScreen extends StatefulWidget {
  const SignatureScreen({super.key});

  @override
  State<SignatureScreen> createState() => _SignatureScreenState();
}

class _SignatureScreenState extends State<SignatureScreen> {
  int _round = 0;

  Future<void> _upload(ImageSource source) async {
    final file = await _pickPhoto(context, source);
    if (file == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    await guard(
        context,
        () async => api.postFile('/demolition/my-signature', await file.readAsBytes(), file.name, docType(file.name)!, const {},
            method: 'PUT'),
        done: 'Saved'.tr);
    if (mounted) setState(() => _round++);
  }

  Future<void> _remove() async {
    if (!await confirm(context, 'My signature'.tr, 'Remove your signature picture?'.tr, ok: 'Remove'.tr) || !mounted) return;
    final api = AppScope.of(context).session.api;
    await guard(context, () => api.deleteJson('/demolition/my-signature'), done: 'Removed'.tr);
    if (mounted) setState(() => _round++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'My signature'.tr,
        body: Loader<(Uint8List?,)>(
          key: ValueKey(_round),
          load: (api) async => (await mySignature(api),),
          builder: (c, got, _) => ListView(padding: const EdgeInsets.all(16), children: [
            hint('Sign on plain white paper with a dark pen and photograph it close up. Only you can see it, and only '
                'your own approval or sending for approval puts it on a letter.'.tr),
            gap(14),
            if (got.$1 == null)
              Text('No signature uploaded yet.'.tr, style: TextStyle(color: textMuted))
            else
              Image.memory(got.$1!, height: 140),
            gap(14),
            FilledButton(onPressed: () => _upload(ImageSource.camera), child: Text('Photograph my signature'.tr)),
            gap(8),
            OutlinedButton(onPressed: () => _upload(ImageSource.gallery), child: Text('Choose a picture'.tr)),
            if (got.$1 != null) ...[gap(8), TextButton(onPressed: _remove, child: Text('Remove'.tr))],
          ]),
        ),
      );
}

/// Rewrite the heading and every line of the wording. Pops true once saved.
class AgreementEditor extends StatefulWidget {
  const AgreementEditor(this.agreement, {super.key});
  final Map agreement;

  @override
  State<AgreementEditor> createState() => _AgreementEditorState();
}

class _AgreementEditorState extends State<AgreementEditor> {
  late final _title = TextEditingController(text: '${widget.agreement['title']}');
  late final _body = TextEditingController(text: '${widget.agreement['body']}');
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (!await confirm(context, 'Start again'.tr, 'Replace your wording with the template?'.tr) || !mounted) return;
    final api = AppScope.of(context).session.api;
    await guard(context, () async {
      final t = await api.getJson('/demolition/buildings/${widget.agreement['building_id']}/agreement-template') as Map;
      _title.text = '${t['title'] ?? ''}';
      _body.text = '${t['body'] ?? ''}';
    });
  }

  Future<void> _save() async {
    final problem = wordingProblem(_title.text, _body.text);
    if (problem != null) return setState(() => _problem = problem);
    setState(() {
      _busy = true;
      _problem = null;
    });
    final api = AppScope.of(context).session.api;
    try {
      await api.putJson('/demolition/agreements/${widget.agreement['id']}',
          {'title': _title.text.trim(), 'body': _body.text.trim(), 'revision': widget.agreement['revision']});
      if (!mounted) return;
      snack(context, 'Saved'.tr);
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          if (e.status != 401) _problem = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Rewrite {0}'.trf([widget.agreement['number']]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: _title, maxLength: 160, decoration: InputDecoration(labelText: 'Heading'.tr)),
          hint('Leave an empty line between paragraphs and fill in every ____ . The signature and witness lines are '
              'added on the printout.'.tr),
          gap(),
          TextField(
            controller: _body,
            minLines: 14,
            maxLines: null,
            decoration: InputDecoration(labelText: 'Wording'.tr, alignLabelWithHint: true),
          ),
          if (_problem != null) ...[gap(), Text(_problem!, style: const TextStyle(color: badRed))],
          gap(14),
          FilledButton(onPressed: _busy ? null : _save, child: Text('Save'.tr)),
          gap(8),
          TextButton(onPressed: _busy ? null : _reset, child: Text('Start again from the template'.tr)),
        ]),
      );
}

/// The owner reads the whole wording, then approves and signs, or sends it back.
class AgreementApproval extends StatefulWidget {
  const AgreementApproval(this.id, {super.key});
  final String id;

  @override
  State<AgreementApproval> createState() => _AgreementApprovalState();
}

class _AgreementApprovalState extends State<AgreementApproval> {
  bool _read = false;
  bool _busy = false;
  int _round = 0;

  Future<void> _act(String what, Map<String, Object?> body, String done) async {
    setState(() => _busy = true);
    final api = AppScope.of(context).session.api;
    final ok = await guard(context, () => api.postJson('/demolition/agreements/${widget.id}/$what', body), done: done);
    if (!mounted) return;
    if (ok) return Navigator.pop(context);
    setState(() {
      _busy = false;
      _read = false;
      _round++; // show what the server really holds
    });
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Read and approve'.tr,
        body: Loader<(Map, Uint8List?)>(
          key: ValueKey(_round),
          load: (api) async => (await api.getJson('/demolition/agreements/${widget.id}') as Map, await mySignature(api)),
          builder: (c, got, _) {
            final (a, signature) = got;
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('${a['title']}', style: serif(22)),
              hint('{0} {1} · with {2} · prepared by {3}'.trf([a['building_code'], a['building_name'], a['party_name'] ?? '', a['prepared_by_name'] ?? ''])),
              gap(),
              SelectableText('${a['body']}'),
              gap(14),
              if (signature == null) ...[
                Text('You have not uploaded your signature yet.'.tr, style: TextStyle(color: badRed)),
                TextButton(
                  onPressed: () async {
                    await pushScoped(c, const SignatureScreen());
                    if (mounted) setState(() => _round++);
                  },
                  child: Text('My signature'.tr),
                ),
              ] else
                Image.memory(signature, height: 70, alignment: Alignment.centerLeft),
              hint(_ink),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text('I have read all of it and approve it with my signature'.tr),
                value: _read,
                onChanged: (v) => setState(() => _read = v == true),
              ),
              FilledButton(
                onPressed: _read && signature != null && !_busy
                    ? () => _act('approve', {'revision': a['revision']}, 'Approved and signed'.tr)
                    : null,
                child: Text('Approve and sign'.tr),
              ),
              gap(8),
              if (a['status'] == 'pending') ...[
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          final why = await askWhy(c, 'Send back'.tr, 'Why is it sent back?'.tr);
                          if (why != null && mounted) await _act('send-back', {'reason': why}, 'Sent back'.tr);
                        },
                  child: Text('Send back'.tr),
                ),
                gap(8),
              ],
              OutlinedButton(
                onPressed: () async {
                  if (await pushScoped<bool>(c, AgreementEditor(a)) == true && mounted) {
                    setState(() {
                      _read = false;
                      _round++;
                    });
                  }
                },
                child: Text('Rewrite'.tr),
              ),
            ]);
          },
        ),
      );
}

/// A building's agreement: write it, send it, approve it, print it and keep the signed copy.
class AgreementScreen extends StatefulWidget {
  const AgreementScreen(this.building, {super.key});
  final Map building;

  @override
  State<AgreementScreen> createState() => _AgreementScreenState();
}

class _AgreementScreenState extends State<AgreementScreen> {
  int _round = 0;

  void _reload() {
    if (mounted) setState(() => _round++);
  }

  ApiClient get _api => AppScope.of(context).session.api;

  Future<void> _do(Future<void> Function(ApiClient api) call, [String done = 'Saved']) async {
    final api = _api;
    await guard(context, () => call(api), done: done.tr);
    _reload(); // after a refusal too: show what the server really holds
  }

  Future<void> _edit(Map a) async {
    await pushScoped(context, AgreementEditor(a));
    _reload();
  }

  Future<void> _start() async {
    final api = _api;
    Map? a;
    final ok = await guard(context,
        () async => a = await api.postJson('/demolition/buildings/${widget.building['id']}/agreements', <String, Object>{}) as Map,
        done: 'Draft written: fill in the blanks'.tr);
    if (!mounted) return;
    if (ok) {
      await _edit(a!);
    } else {
      _reload();
    }
  }

  Future<void> _upload(Map a, ImageSource source) async {
    final file = await _pickPhoto(context, source);
    if (file == null || !mounted) return;
    final v = await showForm(context, 'Signed copy'.tr, [F('signed_on', 'Both signed on'.tr, kind: K.date, initial: a['signed_on'])]);
    if (v == null || !mounted) return;
    await _do(
        (api) async => api.postFile('/demolition/agreements/${a['id']}/signed-copy', await file.readAsBytes(), file.name,
            docType(file.name)!, {'signed_on': '${v['signed_on']}'}),
        'Signed copy kept'.tr);
  }

  Future<void> _openSigned(Map a, int index) async {
    final path = '/demolition/agreements/${a['id']}/signed-copy/$index';
    if ((a['signed_files'] as List)[index] == 'application/pdf') {
      return openPdf(context, path, '${a['number']}-signed-${index + 1}');
    }
    final api = _api;
    Uint8List? bytes;
    await guard(context, () async => bytes = await api.getBytes(path));
    if (bytes != null && mounted) {
      await infoSheet(context, 'Signed copy {0}'.trf([index + 1]), [InteractiveViewer(child: Image.memory(bytes!))]);
    }
  }

  List<Widget> _buttons(BuildContext c, Map? a, Set<String> may) {
    Widget button(String label, VoidCallback onPressed, {bool primary = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: primary ? FilledButton(onPressed: onPressed, child: Text(label)) : OutlinedButton(onPressed: onPressed, child: Text(label)),
        );
    final id = a?['id'];
    return [
      if (may.contains('start')) button('Write agreement'.tr, _start, primary: true),
      if (may.contains('approve'))
        button('Read and approve'.tr, () async {
          await pushScoped(c, AgreementApproval('$id'));
          _reload();
        }, primary: true),
      if (may.contains('submit'))
        button('Send for approval'.tr, () => _do((api) => api.postJson('/demolition/agreements/$id/submit', <String, Object>{})), primary: true),
      if (may.contains('edit')) button('Rewrite'.tr, () => _edit(a!)),
      if (may.contains('pdf')) button('Open / print'.tr, () => openPdf(c, '/demolition/agreements/$id/pdf', '${a!['number']}')),
      if (may.contains('upload')) ...[
        button('Photograph the signed copy'.tr, () => _upload(a!, ImageSource.camera), primary: true),
        button('Choose a picture of it'.tr, () => _upload(a!, ImageSource.gallery)),
      ],
      if (may.contains('signed'))
        for (var i = 0; i < (a!['signed_files'] as List).length; i++) button('Open signed copy {0}'.trf([i + 1]), () => _openSigned(a, i)),
      if (may.contains('reopen'))
        button('Reopen to change'.tr, () => _do((api) => api.postJson('/demolition/agreements/$id/reopen', <String, Object>{}))),
      if (may.contains('cancel'))
        button('Cancel agreement'.tr, () async {
          final why = await askWhy(c, 'Cancel agreement'.tr, 'Why is it cancelled?'.tr);
          if (why != null && mounted) await _do((api) => api.postJson('/demolition/agreements/$id/cancel', {'reason': why}));
        }),
      if (may.contains('delete'))
        button('Delete draft'.tr, () async {
          if (await confirm(c, 'Delete draft'.tr, 'Delete draft {0}?'.trf([a!['number']]), ok: 'Delete'.tr) && mounted) {
            await _do((api) => api.deleteJson('/demolition/agreements/$id'), 'Deleted'.tr);
          }
        }),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    final b = widget.building;
    if (b['client_kind'] != 'private') {
      return Screen(title: 'Agreement'.tr, body: Padding(padding: const EdgeInsets.all(16), child: Text(_government)));
    }
    return Screen(
      title: 'Agreement'.tr,
      subtitle: '${b['code']}  ${b['name']}',
      body: Loader<List>(
        key: ValueKey(_round),
        load: (api) async => await api.getJson('/demolition/agreements', {'building_id': '${b['id']}'}) as List,
        builder: (c, rows, _) {
          // the one in force, else the latest cancelled one
          final a = (rows.where((r) => r['status'] != 'cancelled').firstOrNull ?? rows.firstOrNull) as Map?;
          final may = agreementActions(a, write: s.can(_write, b['place_id']), approve: s.can(approveRight));
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(a == null ? 'No agreement written yet.'.tr : agreementStatus(a), style: const TextStyle(fontWeight: FontWeight.w600)),
            gap(14),
            ..._buttons(c, a, may),
            if (s.can(signatureRight)) TextButton(onPressed: () => pushScoped(c, const SignatureScreen()), child: Text('My signature'.tr)),
            if (a != null) ...[
              heading('${a['title']}'),
              SelectableText('${a['body']}'),
            ],
          ]);
        },
      ),
    );
  }
}

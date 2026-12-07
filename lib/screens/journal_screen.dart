import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'documents_page.dart' show checkDocument, docType;

// The website's Journal: write a post, add photos, preview it and publish it. A manager sends a
// post for approval; the owner approves it, sends it back with a note, or takes it down. As the
// desktop's ui/journal_screen.py. Every change quotes the version that was read, so nobody
// overwrites or approves text they have not seen.

const _base = '/site/journal';
const _publishRight = 'site:journal:publish';

const postStatus = {
  'editing': 'Draft',
  'submitted': 'Waiting for approval',
  'returned': 'Sent back',
  'live': 'On the website',
  'live_with_changes': 'On the website, changes not published',
};

/// What the editor holds for [post]: the draft being worked on, else what is on the website.
Map<String, Object?> postContent(Map? post) {
  final c = (post?['draft'] ?? post?['live']) as Map?;
  return {
    'title': '${c?['title'] ?? ''}',
    'summary': '${c?['summary'] ?? ''}',
    'body': '${c?['body'] ?? ''}',
    'tags': [for (final t in (c?['tags'] as List? ?? const [])) '$t'],
    'cover_photo_id': c?['cover_photo_id'],
  };
}

List<String> parseTags(String text) => [for (final t in text.split(',')) if (t.trim().isNotEmpty) t.trim()];

String? postProblem(Map<String, Object?> content) {
  if ('${content['title']}'.isEmpty) return 'Give the post a title first.';
  final tags = content['tags'] as List;
  if (tags.length > 5 || tags.any((t) => '$t'.length > 30)) return 'Up to 5 tags, each 30 letters at most.';
  return null;
}

String postState(Map? post) {
  if (post == null) return 'New post';
  var words = postStatus[post['draft'] == null ? 'live' : post['draft_state'] ?? 'editing'] ?? '';
  if (post['live'] != null && post['draft'] != null) words += ' (the website still shows the earlier version)';
  if (post['review_note'] != null) words += '\nSent back: ${post['review_note']}';
  if (post['can_edit'] != true) words += '\nSomeone else wrote this: you can read it.';
  return words;
}

/// Which buttons the editor offers. [dirty]: the text on screen is not what was saved.
({bool edit, bool submit, bool publish, bool sendBack, bool takeDown, bool delete, bool approve}) postButtons(
    Map? post, bool mayPublish,
    {bool dirty = false}) {
  final edit = post == null || post['can_edit'] == true;
  final boss = post == null ? mayPublish : post['can_publish'] == true;
  final submitted = post?['draft_state'] == 'submitted';
  final waiting = post == null || post['draft'] != null || dirty;
  return (
    edit: edit,
    submit: edit && !boss && waiting && (!submitted || dirty),
    publish: boss && waiting,
    sendBack: boss && submitted,
    takeDown: boss && post?['live'] != null,
    delete: post != null && edit && (boss || post['published_on'] == null),
    approve: submitted && post?['mine'] != true,
  );
}

/// A photo's words as they may stand inside ![ ] (the server refuses these there).
String altWords(Object? alt) => '${alt ?? ''}'.replaceAll(RegExp(r'[\[\]`\\<]'), '').trim();

final _picture = RegExp(r'^!\[([^\]]*)\]\(([^)\s]+)\)$');
final _inline = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*|\[([^\]]*)\]\(([^)\s]+)\)');

/// The post's paragraphs as (kind, words, picture address): 'heading', 'item', 'picture' or 'text'.
List<(String, String, String?)> previewBlocks(String body) {
  final out = <(String, String, String?)>[];
  final para = <String>[];
  void flush() {
    if (para.isNotEmpty) out.add(('text', para.join(' '), null));
    para.clear();
  }

  for (final raw in body.split('\n')) {
    final line = raw.trim();
    final picture = _picture.firstMatch(line);
    if (line.isEmpty) {
      flush();
    } else if (picture != null) {
      flush();
      out.add(('picture', picture.group(1)!, picture.group(2)));
    } else if (line.startsWith('#')) {
      flush();
      out.add(('heading', line.replaceFirst(RegExp(r'^#+\s*'), ''), null));
    } else if (line.startsWith('- ') || line.startsWith('* ')) {
      flush();
      out.add(('item', line.substring(2), null));
    } else {
      para.add(line);
    }
  }
  flush();
  return out;
}

/// Where every link in the post really goes, so it can be checked before publishing.
List<String> postLinks(String body) => [
      for (final m in RegExp(r'(?<!!)\[([^\]]*)\]\(([^)\s]+)\)').allMatches(body)) '${m.group(1)} → ${m.group(2)}',
    ];

TextSpan _rich(String text) {
  final spans = <InlineSpan>[];
  var at = 0;
  for (final m in _inline.allMatches(text)) {
    spans.add(TextSpan(text: text.substring(at, m.start)));
    if (m.group(1) != null) {
      spans.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
    } else if (m.group(2) != null) {
      spans.add(TextSpan(text: m.group(2), style: const TextStyle(fontStyle: FontStyle.italic)));
    } else {
      spans.add(TextSpan(text: m.group(3), style: const TextStyle(decoration: TextDecoration.underline)));
    }
    at = m.end;
  }
  spans.add(TextSpan(text: text.substring(at)));
  return TextSpan(children: spans);
}

class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  int _round = 0;

  Future<void> _edit(String? id) async {
    final api = AppScope.of(context).session.api;
    Map? post;
    if (id != null && !await guard(context, () async => post = await api.getJson('$_base/$id') as Map)) return;
    if (!mounted) return;
    await pushScoped(context, PostEditor(post: post));
    if (mounted) setState(() => _round++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Journal',
        subtitle: "Posts for the website's Journal",
        fab: addFab('New post', () => _edit(null)),
        body: Loader<List>(
          key: ValueKey(_round),
          load: (api) async => await api.getJson(_base) as List,
          builder: (c, posts, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
            hint("A manager's post goes on the website when the owner approves it."),
            gap(),
            if (posts.isEmpty) const Text('No posts yet. Write one with New post.', style: TextStyle(color: textMuted)),
            for (final p in posts)
              RowCard(
                title: '${p['title']}',
                lines: [
                  postStatus[p['status']] ?? '${p['status']}',
                  '${p['mine'] == true ? 'You' : 'Someone else'} · changed ${showDate(p['updated_at'])}',
                ],
                onTap: () => _edit('${p['id']}'),
              ),
          ]),
        ),
      );
}

/// One post. [post] is the server's record, or null for a new one (made on the first save).
class PostEditor extends StatefulWidget {
  const PostEditor({super.key, this.post});
  final Map? post;

  @override
  State<PostEditor> createState() => _PostEditorState();
}

class _PostEditorState extends State<PostEditor> {
  final _title = TextEditingController();
  final _summary = TextEditingController();
  final _tags = TextEditingController();
  final _body = TextEditingController();
  Map? _post;
  Object? _cover;
  String _saved = '';
  bool _busy = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _load(widget.post);
  }

  @override
  void dispose() {
    _title.dispose();
    _summary.dispose();
    _tags.dispose();
    _body.dispose();
    super.dispose();
  }

  void _load(Map? post) {
    _post = post;
    final c = postContent(post);
    _title.text = '${c['title']}';
    _summary.text = '${c['summary']}';
    _tags.text = (c['tags'] as List).join(', ');
    _body.text = '${c['body']}';
    _cover = c['cover_photo_id'];
    _saved = jsonEncode(_content);
  }

  Map<String, Object?> get _content => {
        'title': _title.text.trim(),
        'summary': _summary.text.trim(),
        'body': _body.text.trim(),
        'tags': parseTags(_tags.text),
        'cover_photo_id': _cover,
      };

  bool get _dirty => jsonEncode(_content) != _saved;
  List<Map> get _photos => (_post?['photos'] as List? ?? const []).cast<Map>();
  ApiClient get _api => AppScope.of(context).session.api;

  /// Run a server step with the buttons off; true when it went through.
  Future<bool> _step(Future<void> Function() call, {String? done}) async {
    setState(() => _busy = true);
    final ok = await guard(context, call, done: done);
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<bool> _save({String? done = 'Saved'}) async {
    final content = _content;
    final problem = postProblem(content);
    if (problem != null) {
      snack(context, problem);
      return false;
    }
    final api = _api;
    return _step(() async {
      final saved = _post == null
          ? await api.postJson(_base, content)
          : await api.putJson('$_base/${_post!['id']}', {...content, 'version': _post!['version']});
      _post = saved as Map;
      _saved = jsonEncode(content);
    }, done: done);
  }

  /// Save what is on screen if it differs, then publish or submit that exact version.
  Future<void> _send(String step, String done) async {
    final mayEdit = _post == null || _post!['can_edit'] == true;
    if ((_post == null || (mayEdit && _dirty)) && !await _save(done: null)) return;
    if (!mounted) return;
    final api = _api;
    await _step(() async => _load(await api.postJson('$_base/${_post!['id']}/$step', {'version': _post!['version']}) as Map),
        done: done);
  }

  bool _unsaved() {
    if (_dirty) snack(context, 'You changed the text. Save or publish it first.');
    return _dirty;
  }

  Future<void> _sendBack() async {
    if (_unsaved()) return;
    final v = await showForm(context, 'Send back', const [F('note', 'What should be changed?', kind: K.multiline, required: true)],
        ok: 'Send back', check: (v) => '${v['note']}'.length > 500 ? 'Up to 500 characters.' : null);
    if (v == null || !mounted) return;
    final api = _api;
    await _step(
        () async => _load(await api.postJson('$_base/${_post!['id']}/return', {'version': _post!['version'], 'note': v['note']}) as Map),
        done: 'Sent back');
  }

  Future<void> _takeDown() async {
    if (_unsaved()) return;
    if (!await confirm(context, 'Take off the website', 'Take this post off the website? It is kept here as a draft.') || !mounted) return;
    final api = _api;
    await _step(() async => _load(await api.postJson('$_base/${_post!['id']}/unpublish', {'version': _post!['version']}) as Map),
        done: 'Taken off the website');
  }

  Future<void> _delete() async {
    final live = _post!['live'] != null ? ' It is on the website now.' : '';
    if (!await confirm(context, 'Delete post', 'Delete this post and its photos for good?$live', ok: 'Delete') || !mounted) return;
    final api = _api;
    if (await _step(() => api.deleteJson('$_base/${_post!['id']}', {'version': '${_post!['version']}'}), done: 'Deleted')) {
      _leave();
    }
  }

  void _leave() {
    if (!mounted) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> _addPhoto(ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source, maxWidth: 2400, imageQuality: 90);
    if (file == null || !mounted) return;
    final problem = (docType(file.name)?.startsWith('image/') ?? false)
        ? checkDocument(file.name, await file.length())
        : 'Only photos (JPG, PNG, WebP) can be added.';
    if (!mounted) return;
    if (problem != null) return snack(context, problem);
    final v = await showForm(context, 'Add a photo',
        const [F('alt', 'What does the photo show?', hint: 'Read aloud to people who cannot see it')], ok: 'Add');
    if (v == null || !mounted) return;
    if (_post == null && !await _save(done: null)) return;
    if (!mounted) return;
    final api = _api;
    final alt = '${v['alt'] ?? ''}';
    await _step(() async {
      final photo = await api.postFile('$_base/${_post!['id']}/photos', await file.readAsBytes(), file.name, docType(file.name)!,
          {if (alt.isNotEmpty) 'alt': alt.length > 200 ? alt.substring(0, 200) : alt});
      _post = {..._post!, 'photos': [..._photos, photo as Map]};
    }, done: 'Photo added');
  }

  /// Put [text] where the cursor is (at the end when the box was never touched).
  void _insert(String Function(String selected) make) {
    final at = _body.selection.isValid ? _body.selection : TextSelection.collapsed(offset: _body.text.length);
    final text = make(at.textInside(_body.text));
    setState(() {
      _body.value = TextEditingValue(
        text: _body.text.replaceRange(at.start, at.end, text),
        selection: TextSelection.collapsed(offset: at.start + text.length),
      );
    });
  }

  void _startLine(String mark) {
    final at = _body.selection.isValid ? _body.selection.start : _body.text.length;
    final start = at == 0 ? 0 : _body.text.lastIndexOf('\n', at - 1) + 1;
    setState(() {
      _body.value = TextEditingValue(
        text: _body.text.replaceRange(start, start, mark),
        selection: TextSelection.collapsed(offset: at + mark.length),
      );
    });
  }

  Future<void> _link() async {
    final v = await showForm(context, 'Add a link', const [F('address', 'Address', required: true, hint: 'https://… or a page such as /shop')],
        ok: 'Add');
    if (v != null && mounted) _insert((words) => '[${words.isEmpty ? 'link' : words}](${v['address']})');
  }

  void _photoMenu(Map photo) {
    actionSheet(context, '${photo['alt'] ?? 'Photo'}', [
      ('Insert in text', () => _insert((_) => '\n\n![${altWords(photo['alt'])}](${photo['url']})\n\n')),
      (_cover == photo['id'] ? 'Remove cover' : 'Use as cover', () => setState(() => _cover = _cover == photo['id'] ? null : photo['id'])),
    ]);
  }

  TextField _field(TextEditingController c, String label, bool edit, {int? max, int lines = 1, String? hintText}) => TextField(
        controller: c,
        readOnly: !edit,
        maxLength: max,
        minLines: lines,
        maxLines: lines == 1 ? 1 : null,
        onChanged: (_) => setState(() {}), // the buttons follow what is unsaved
        decoration: InputDecoration(labelText: label, hintText: hintText, alignLabelWithHint: lines > 1),
      );

  @override
  Widget build(BuildContext context) {
    final may = postButtons(_post, AppScope.of(context).session.can(_publishRight), dirty: _dirty);
    Widget button(String label, VoidCallback onPressed, {bool primary = false}) => primary
        ? FilledButton(onPressed: _busy ? null : onPressed, child: Text(label))
        : OutlinedButton(onPressed: _busy ? null : onPressed, child: Text(label));
    return PopScope(
      canPop: _leaving || !(may.edit && _dirty),
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && await confirm(context, 'Close', 'Close without saving your changes?')) _leave();
      },
      child: Screen(
        title: 'Journal post',
        body: ListView(padding: const EdgeInsets.all(16), children: [
          hint(postState(_post)),
          gap(),
          _field(_title, 'Title', may.edit, max: 120),
          _field(_summary, 'Summary', may.edit, max: 200, hintText: 'One sentence shown in the list (needed to publish)'),
          _field(_tags, 'Tags', may.edit, hintText: 'Separated by commas (up to 5)'),
          gap(),
          if (may.edit)
            Wrap(spacing: 8, children: [
              ActionChip(label: const Text('Heading'), onPressed: () => _startLine('## ')),
              ActionChip(label: const Text('Bold'), onPressed: () => _insert((t) => '**${t.isEmpty ? 'text' : t}**')),
              ActionChip(label: const Text('Italic'), onPressed: () => _insert((t) => '*${t.isEmpty ? 'text' : t}*')),
              ActionChip(label: const Text('List'), onPressed: () => _startLine('- ')),
              ActionChip(label: const Text('Link…'), onPressed: _link),
            ]),
          gap(8),
          _field(_body, 'Write the post here', may.edit, max: 20000, lines: 8),
          if (_photos.isNotEmpty) heading('Photos'),
          for (final p in _photos)
            RowCard(
              title: '${p['alt'] ?? 'No description'}',
              lines: [if (p['id'] == _cover) 'Cover'],
              onTap: may.edit ? () => _photoMenu(p) : null,
            ),
          if (may.edit) ...[
            gap(8),
            Row(children: [
              Expanded(child: button('Take a photo', () => _addPhoto(ImageSource.camera))),
              const SizedBox(width: 10),
              Expanded(child: button('Choose a photo', () => _addPhoto(ImageSource.gallery))),
            ]),
          ],
          gap(14),
          button('Preview', () => pushScoped(context, PostPreview(_content, _photos))),
          gap(8),
          if (may.edit) ...[button('Save draft', _save), gap(8)],
          if (may.submit) ...[button('Send for approval', () => _send('submit', 'Sent for approval'), primary: true), gap(8)],
          if (may.publish) ...[
            button(may.approve ? 'Approve and publish' : 'Publish', () => _send('publish', 'Published'), primary: true),
            gap(8),
          ],
          if (may.sendBack) ...[button('Send back…', _sendBack), gap(8)],
          if (may.takeDown) ...[button('Take off the website', _takeDown), gap(8)],
          if (may.delete) button('Delete', _delete),
        ]),
      ),
    );
  }
}

/// The post as it will read. Only the post's own photos are fetched, never an address in the text.
class PostPreview extends StatelessWidget {
  const PostPreview(this.content, this.photos, {super.key});
  final Map<String, Object?> content;
  final List<Map> photos;

  @override
  Widget build(BuildContext context) {
    final body = '${content['body']}';
    final cover = photos.where((p) => p['id'] == content['cover_photo_id']).firstOrNull;
    final links = postLinks(body);
    return Screen(
      title: 'Preview',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('${content['title']}'.isEmpty ? 'No title yet' : '${content['title']}', style: serif(28)),
        gap(8),
        Text('${content['summary']}'.isEmpty ? 'No summary yet' : '${content['summary']}', style: const TextStyle(color: textMuted)),
        gap(12),
        if (cover != null) ...[_Photo('${cover['url']}'), hint('Cover: ${cover['alt'] ?? 'no description'}'), gap(12)],
        for (final (kind, words, url) in previewBlocks(body)) ...[
          if (kind == 'picture' && photos.any((p) => p['url'] == url)) ...[
            _Photo(url!),
            hint(words.isEmpty ? 'No description' : words),
          ] else if (kind == 'picture')
            hint("A picture that is not one of this post's photos.")
          else if (kind == 'heading')
            Text(words, style: serif(22))
          else if (kind == 'item')
            Text.rich(TextSpan(children: [const TextSpan(text: '•  '), _rich(words)]))
          else
            Text.rich(_rich(words)),
          gap(10),
        ],
        gap(12),
        hint(links.isEmpty ? 'No links in this post.' : 'Links in this post:\n${links.join('\n')}'),
      ]),
    );
  }
}

class _Photo extends StatefulWidget {
  const _Photo(this.url);
  final String url;

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  late final _bytes = AppScope.of(context).session.api.getBytes(widget.url);

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _bytes,
        builder: (_, got) {
          const broken = Text('This picture cannot be shown here.', style: TextStyle(color: textMuted));
          if (got.hasError) return broken;
          final bytes = got.data;
          if (bytes == null) return const Center(child: CircularProgressIndicator());
          return Image.memory(bytes, cacheWidth: 900, errorBuilder: (_, _, _) => broken);
        },
      );
}

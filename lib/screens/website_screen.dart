import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../lang.dart';

/// Change what the website says without touching its code. Nothing reaches visitors before it
/// is published. Pictures are chosen on the desktop; everything else is here.
class WebsiteEditorScreen extends StatelessWidget {
  const WebsiteEditorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    Widget tile(String title, String sub, Widget page) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RowCard(title: title, lines: [sub], onTap: () => pushScoped<void>(context, page)),
        );
    return Screen(
      title: 'Website editor'.tr,
      body: ListView(padding: const EdgeInsets.all(16), children: [
        hint('Change what your website says. Visitors see nothing new until you press Publish.'.tr),
        gap(12),
        tile('Page words'.tr, 'The words on each page'.tr, const _WordsPage()),
        tile('Top bar message'.tr, 'The line at the very top'.tr, const _TopBarPage()),
        tile('Home banner'.tr, 'Headline, a few words and a button'.tr, const _BannerPage()),
        if (s.can('comments:comment:review')) tile('Customer reviews'.tr, 'Choose which show on the website'.tr, const _ReviewsPage()),
        tile('Product labels'.tr, 'New, Bestseller, Few left, Offer'.tr, const _RibbonsPage()),
      ]),
    );
  }
}

// ---- page words -----------------------------------------------------------

class _WordsPage extends StatefulWidget {
  const _WordsPage();
  @override
  State<_WordsPage> createState() => _WordsPageState();
}

class _WordsPageState extends State<_WordsPage> {
  int _gen = 0;
  String? _page;

  static String _pageOf(Map t) => '${t['group']}'.split(':').first;

  Future<void> _edit(Map t) async {
    final api = AppScope.of(context).session.api;
    final shown = t['draft'] ?? t['value'] ?? t['original'];
    final v = await showForm(context, '${t['label']}', [
      F('value', 'Words'.tr, kind: (t['lines'] ?? 1) > 1 ? K.multiline : K.text, initial: shown),
    ], about: '{0} letters at most. The original: {1}'.trf([t['max_length'], '${t['original']}'.length > 120 ? '${t['original']}'.substring(0, 120) : t['original']]),
        check: (v) => '${v['value'] ?? ''}'.length > (t['max_length'] as int) ? 'Too long.'.tr : null);
    if (v == null || !mounted) return;
    if (await guard(context, () async => api.putJson('/site/texts/${t['key']}', {'value': v['value']}), done: 'Draft saved'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _post(String path, String done) async {
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.postJson(path, {}), done: done)) setState(() => _gen++);
  }

  Future<void> _preview() async {
    final api = AppScope.of(context).session.api;
    String? url;
    if (!await guard(context, () async => url = (await api.postJson('/site/texts/preview-link', {}) as Map)['url'] as String?) || url == null) return;
    await launchUrl(Uri.parse(url!), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Page words'.tr,
        body: Loader<List>(
          key: ValueKey(_gen),
          load: (api) async => (await api.getJson('/site/texts') as List?) ?? [],
          builder: (c, rows, reload) {
            final pages = {for (final t in rows.cast<Map>()) _pageOf(t)}.toList()..sort();
            final page = _page != null && pages.contains(_page) ? _page! : (pages.isEmpty ? '' : pages.first);
            final drafts = rows.where((t) => (t as Map)['draft'] != null).length;
            return ListView(padding: const EdgeInsets.all(16), children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: page.isEmpty ? null : page,
                decoration: InputDecoration(labelText: 'Page'.tr),
                items: [for (final p in pages) DropdownMenuItem(value: p, child: Text(p))],
                onChanged: (v) => setState(() => _page = v),
              ),
              gap(12),
              for (final t in rows.cast<Map>().where((t) => _pageOf(t) == page))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: '${t['label']}',
                    lines: ['${t['draft'] ?? t['value'] ?? t['original']}'.replaceAll('\n', ' ')],
                    trailing: t['draft'] != null ? StatusChip('Draft'.tr, brandGold) : null,
                    onTap: () => actionSheet(context, '${t['label']}', [
                      ('Change the words'.tr, () => _edit(t)),
                      if (t['draft'] != null || t['value'] != null)
                        ('Put the original back'.tr, () async {
                          final api = AppScope.of(context).session.api;
                          if (await guard(context, () async => api.putJson('/site/texts/${t['key']}', {'value': null}), done: 'Draft saved'.tr)) {
                            setState(() => _gen++);
                          }
                        }),
                    ]),
                  ),
                ),
              gap(12),
              hint(drafts == 0 ? 'No changes waiting.'.tr : '{0} change(s) waiting to be published.'.trf([drafts])),
              gap(8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(onPressed: _preview, child: Text('Preview on website'.tr)),
                FilledButton(
                    onPressed: drafts == 0
                        ? null
                        : () async {
                            if (await confirm(context, 'Publish?'.tr, 'Visitors will see these changes within about a minute.'.tr) && mounted) {
                              await _post('/site/texts/publish', 'Published'.tr);
                            }
                          },
                    child: Text('Publish'.tr)),
                OutlinedButton(
                    onPressed: drafts == 0
                        ? null
                        : () async {
                            if (await confirm(context, 'Throw away the changes?'.tr, 'Every draft is lost.'.tr) && mounted) {
                              await _post('/site/texts/discard', 'Changes thrown away'.tr);
                            }
                          },
                    child: Text('Throw away changes'.tr)),
              ]),
            ]);
          },
        ),
      );
}

// ---- top bar and banner ---------------------------------------------------

class _TopBarPage extends StatelessWidget {
  const _TopBarPage();
  @override
  Widget build(BuildContext context) => _OneBlock(
        title: 'Top bar message'.tr,
        path: '/site/announcement',
        fields: (v) => [
          F('message', 'Message'.tr, required: true, initial: v['message'], hint: 'Pongal offer: free delivery this week'.tr),
          F('link_url', 'Link (optional)'.tr, initial: v['link_url'], hint: '/shop'),
          F('link_label', 'Words on the link'.tr, initial: v['link_label']),
          F('starts_on', 'From date (optional)'.tr, kind: K.optDate, initial: v['starts_on']),
          F('ends_on', 'Until date (optional)'.tr, kind: K.optDate, initial: v['ends_on']),
          F('enabled', 'Show it on the website'.tr, kind: K.flag, initial: v['enabled'] ?? true),
        ],
        summary: (v) => ['${v['message']}', if (v['link_label'] != null) '${v['link_label']} → ${v['link_url'] ?? ''}'],
      );
}

class _BannerPage extends StatelessWidget {
  const _BannerPage();
  @override
  Widget build(BuildContext context) => _OneBlock(
        title: 'Home banner'.tr,
        path: '/site/banner',
        fields: (v) => [
          F('headline', 'Headline'.tr, required: true, initial: v['headline']),
          F('body', 'A few words'.tr, initial: v['body']),
          F('media_kind', 'Picture or video'.tr, kind: K.choice, initial: v['media_kind'] ?? 'none', choices: [
            ('No picture or video'.tr, 'none'),
            ('A picture (chosen on the desktop)'.tr, 'image'),
            ('A YouTube video'.tr, 'youtube'),
            ('An Instagram reel'.tr, 'instagram'),
          ]),
          F('media_link', 'Video link (for a video)'.tr, initial: v['media_link']),
          F('button_url', 'Button goes to (optional)'.tr, initial: v['button_url']),
          F('button_label', 'Words on the button'.tr, initial: v['button_label']),
          F('starts_on', 'From date (optional)'.tr, kind: K.optDate, initial: v['starts_on']),
          F('ends_on', 'Until date (optional)'.tr, kind: K.optDate, initial: v['ends_on']),
          F('enabled', 'Show it on the website'.tr, kind: K.flag, initial: v['enabled'] ?? true),
        ],
        summary: (v) => ['${v['headline']}', if ('${v['body'] ?? ''}'.isNotEmpty) '${v['body']}'],
      );
}

/// A single saved block (the top bar message, the banner): what is saved now, and a form to change it.
class _OneBlock extends StatefulWidget {
  const _OneBlock({required this.title, required this.path, required this.fields, required this.summary});
  final String title, path;
  final List<F> Function(Map v) fields;
  final List<String> Function(Map v) summary;
  @override
  State<_OneBlock> createState() => _OneBlockState();
}

class _OneBlockState extends State<_OneBlock> {
  int _gen = 0;

  Future<void> _change(Map saved) async {
    final saved2 = await formUntilSaved(
      context,
      widget.title,
      {...saved},
      (v) => widget.fields(v),
      (api, v) async {
        await api.putJson(widget.path, {...v, 'enabled': v['enabled'] != false});
        return true;
      },
    );
    if (saved2 && mounted) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: widget.title,
        body: Loader<Map?>(
          key: ValueKey(_gen),
          load: (api) async => await api.getJson(widget.path) as Map?,
          builder: (c, saved, reload) => ListView(padding: const EdgeInsets.all(16), children: [
            if (saved == null) hint('Nothing saved yet.'.tr) else ...[
              WarmCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final l in widget.summary(saved)) Text(l)])),
              gap(6),
              hint(saved['showing_now'] == true
                  ? 'On the website now.'.tr
                  : 'Saved, but not showing now (switched off or outside its dates).'.tr),
            ],
            gap(12),
            FilledButton(onPressed: () => _change(saved ?? {}), child: Text('Change'.tr)),
          ]),
        ),
      );
}

// ---- reviews and product labels -------------------------------------------

class _ReviewsPage extends StatefulWidget {
  const _ReviewsPage();
  @override
  State<_ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends State<_ReviewsPage> {
  int _gen = 0;

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Customer reviews'.tr,
        body: Loader<List>(
          key: ValueKey(_gen),
          load: (api) async => (await api.getJson('/comments', {'status': 'all'}) as List?) ?? [],
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.all(16), children: [
            hint('Customers write these. Only the ones you approve show on the home page.'.tr),
            gap(12),
            if (rows.isEmpty) hint('No reviews yet.'.tr),
            for (final r in rows.cast<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${r['display_name'] ?? ''}${'${r['place'] ?? ''}'.isEmpty ? '' : ', ${r['place']}'}',
                  lines: ['${r['body'] ?? ''}', if ('${r['piece'] ?? ''}'.isNotEmpty) '${r['piece']}'],
                  trailing: StatusChip(
                      switch ('${r['status']}') { 'approved' => 'On the website'.tr, 'hidden' => 'Hidden'.tr, _ => 'Waiting for you'.tr },
                      switch ('${r['status']}') { 'approved' => okGreen, 'hidden' => textMuted, _ => brandGold }),
                  onTap: () => actionSheet(context, 'Review'.tr, [
                    for (final st in [('Show on website'.tr, 'approved'), ('Hide'.tr, 'hidden')])
                      (st.$1, () async {
                        final api = AppScope.of(context).session.api;
                        if (await guard(context, () async => api.patchJson('/comments/${r['id']}', {'status': st.$2}))) {
                          setState(() => _gen++);
                        }
                      }),
                  ]),
                ),
              ),
          ]),
        ),
      );
}

class _RibbonsPage extends StatefulWidget {
  const _RibbonsPage();
  @override
  State<_RibbonsPage> createState() => _RibbonsPageState();
}

class _RibbonsPageState extends State<_RibbonsPage> {
  int _gen = 0;
  String _q = '';

  static List<(String, String?)> get _ribbons => [
        ('No label'.tr, null),
        ('New'.tr, 'new'),
        ('Bestseller'.tr, 'bestseller'),
        ('Few left'.tr, 'few_left'),
        ('Offer'.tr, 'offer'),
      ];

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Product labels'.tr,
        body: Loader<List>(
          key: ValueKey(_gen),
          load: (api) async => (await api.getJson('/site/ribbons') as List?) ?? [],
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.all(16), children: [
            searchBox((v) => setState(() => _q = v.toLowerCase()), 'Search product'.tr),
            gap(12),
            for (final r in rows.cast<Map>().where((r) => '${r['name']}'.toLowerCase().contains(_q)))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${r['name']}',
                  lines: [_ribbons.firstWhere((x) => x.$2 == r['ribbon'], orElse: () => _ribbons.first).$1],
                  onTap: () => actionSheet(context, '${r['name']}', [
                    for (final x in _ribbons)
                      (x.$1, () async {
                        final api = AppScope.of(context).session.api;
                        if (await guard(context, () async => api.putJson('/site/ribbons/${r['item_id']}', {'ribbon': x.$2}))) {
                          setState(() => _gen++);
                        }
                      }),
                  ]),
                ),
              ),
          ]),
        ),
      );
}

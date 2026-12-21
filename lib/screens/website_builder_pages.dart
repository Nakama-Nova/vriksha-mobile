import 'package:flutter/material.dart';

import '../kit.dart';
import '../lang.dart';

class PagesManagerPage extends StatefulWidget {
  const PagesManagerPage({super.key});
  @override
  State<PagesManagerPage> createState() => _PagesManagerPageState();
}

class _PagesManagerPageState extends State<PagesManagerPage> {
  List<Map<String, dynamic>> _pages = [];
  bool _loaded = false;

  void _hydrate(List raw) {
    if (_loaded) return;
    _pages = [
      for (final p in raw.cast<Map>())
        {
          'slug': '${p['slug'] ?? ''}',
          'title': '${p['title'] ?? ''}',
          'subtitle': '${p['subtitle'] ?? ''}',
          'body': '${p['body'] ?? ''}',
          'published': p['published'] != false,
          'show_in_nav': p['show_in_nav'] == true,
        },
    ];
    _loaded = true;
  }

  Future<void> _edit([int? index]) async {
    final cur = index != null ? _pages[index] : {'slug': '', 'title': '', 'subtitle': '', 'body': '', 'published': true, 'show_in_nav': false};
    final v = await showForm(context, index != null ? 'Edit page'.tr : 'New page'.tr, [
      F('title', 'Title'.tr, initial: cur['title'], required: true),
      F('slug', 'Slug (e.g. teak-care-guide)'.tr, initial: cur['slug'], required: true),
      F('subtitle', 'Subtitle'.tr, initial: cur['subtitle']),
      F('body', 'Body'.tr, kind: K.multiline, initial: cur['body']),
      F('published', 'Published'.tr, kind: K.flag, initial: cur['published']),
      F('show_in_nav', 'Show link in footer'.tr, kind: K.flag, initial: cur['show_in_nav']),
    ]);
    if (v == null || !mounted) return;
    setState(() {
      if (index != null) {
        _pages[index] = Map<String, dynamic>.from(v);
      } else {
        _pages.add(Map<String, dynamic>.from(v));
      }
    });
    await _save();
  }

  Future<void> _save() async {
    final api = AppScope.of(context).session.api;
    await guard(context, () async => api.putJson('/site/pages', {'pages': _pages}), done: 'Pages saved'.tr);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Custom pages'.tr,
        fab: FloatingActionButton(onPressed: () => _edit(), child: const Icon(Icons.add)),
        body: Loader<List>(
          load: (api) async => (await api.getJson('/site/pages') as List?) ?? [],
          builder: (c, data, reload) {
            _hydrate(data);
            return ListView(padding: const EdgeInsets.all(16), children: [
              hint('Create custom CMS pages reachable at /p/slug.'.tr),
              gap(12),
              if (_pages.isEmpty) hint('No custom pages yet. Tap + to create one.'.tr),
              for (var i = 0; i < _pages.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: '${_pages[i]['title']}',
                    lines: ['/p/${_pages[i]['slug']} · ${_pages[i]['published'] == true ? 'Live' : 'Draft'}'],
                    onTap: () => _edit(i),
                  ),
                ),
            ]);
          },
        ),
      );
}

class PromosManagerPage extends StatefulWidget {
  const PromosManagerPage({super.key});
  @override
  State<PromosManagerPage> createState() => _PromosManagerPageState();
}

class _PromosManagerPageState extends State<PromosManagerPage> {
  List<Map<String, dynamic>> _promos = [];
  bool _loaded = false;

  void _hydrate(List raw) {
    if (_loaded) return;
    _promos = [
      for (final p in raw.cast<Map>())
        {
          'code': '${p['code'] ?? ''}',
          'discount_type': '${p['discount_type'] ?? 'percent'}',
          'value': numOf(p['value']).toDouble(),
          'min_order': numOf(p['min_order']).toDouble(),
          'expires_on': p['expires_on'],
          'enabled': p['enabled'] != false,
          'description': '${p['description'] ?? ''}',
        },
    ];
    _loaded = true;
  }

  Future<void> _edit([int? index]) async {
    final cur = index != null ? _promos[index] : {'code': '', 'discount_type': 'percent', 'value': 10.0, 'min_order': 0.0, 'enabled': true, 'description': ''};
    final v = await showForm(context, index != null ? 'Edit promo'.tr : 'New promo'.tr, [
      F('code', 'Code (e.g. HERITAGE10)'.tr, initial: cur['code'], required: true),
      F('discount_type', 'Type'.tr, kind: K.choice, choices: const [('Percent (%)', 'percent'), ('Flat (₹)', 'flat')], initial: cur['discount_type']),
      F('value', 'Discount value'.tr, kind: K.number, initial: '${cur['value']}', required: true),
      F('min_order', 'Minimum order (₹)'.tr, kind: K.number, initial: '${cur['min_order']}'),
      F('description', 'Description'.tr, initial: cur['description']),
      F('enabled', 'Active'.tr, kind: K.flag, initial: cur['enabled']),
    ]);
    if (v == null || !mounted) return;
    final item = {
      'code': '${v['code']}'.trim().toUpperCase(),
      'discount_type': v['discount_type'] ?? 'percent',
      'value': double.tryParse('${v['value']}') ?? 10.0,
      'min_order': double.tryParse('${v['min_order'] ?? 0}') ?? 0.0,
      'expires_on': cur['expires_on'],
      'enabled': v['enabled'] == true,
      'description': '${v['description'] ?? ''}',
    };
    setState(() {
      if (index != null) {
        _promos[index] = item;
      } else {
        _promos.add(item);
      }
    });
    final api = AppScope.of(context).session.api;
    await guard(context, () async => api.putJson('/site/promos', {'promos': _promos}), done: 'Promos saved'.tr);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Promo codes'.tr,
        fab: FloatingActionButton(onPressed: () => _edit(), child: const Icon(Icons.add)),
        body: Loader<List>(
          load: (api) async => (await api.getJson('/site/promos') as List?) ?? [],
          builder: (c, data, reload) {
            _hydrate(data);
            return ListView(padding: const EdgeInsets.all(16), children: [
              if (_promos.isEmpty) hint('No promo codes yet. Tap + to create one.'.tr),
              for (var i = 0; i < _promos.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: '${_promos[i]['code']}',
                    lines: [
                      '${_promos[i]['value']}${_promos[i]['discount_type'] == 'percent' ? '%' : '₹'} · ${_promos[i]['enabled'] == true ? 'Active' : 'Off'}',
                    ],
                    onTap: () => _edit(i),
                  ),
                ),
            ]);
          },
        ),
      );
}

class FormFieldsManagerPage extends StatefulWidget {
  const FormFieldsManagerPage({super.key});
  @override
  State<FormFieldsManagerPage> createState() => _FormFieldsManagerPageState();
}

class _FormFieldsManagerPageState extends State<FormFieldsManagerPage> {
  List<Map<String, dynamic>> _fields = [];
  bool _loaded = false;

  void _hydrate(List raw) {
    if (_loaded) return;
    _fields = [
      for (final f in raw.cast<Map>())
        {
          'id': '${f['id'] ?? ''}',
          'label': '${f['label'] ?? ''}',
          'field_type': '${f['field_type'] ?? 'text'}',
          'required': f['required'] == true,
          'options': [for (final o in ((f['options'] as List?) ?? const [])) '$o'],
          'enabled': f['enabled'] != false,
        },
    ];
    _loaded = true;
  }

  Future<void> _edit([int? index]) async {
    final cur = index != null ? _fields[index] : {'id': '', 'label': '', 'field_type': 'text', 'required': false, 'options': <String>[], 'enabled': true};
    final v = await showForm(context, index != null ? 'Edit field'.tr : 'New field'.tr, [
      F('label', 'Label'.tr, initial: cur['label'], required: true),
      F('id', 'Field ID'.tr, initial: cur['id'], required: true),
      F('field_type', 'Type'.tr, kind: K.choice, choices: const [('Short text', 'text'), ('Long text', 'textarea'), ('Dropdown', 'select')], initial: cur['field_type']),
      F('options', 'Options (comma-separated)'.tr, initial: (cur['options'] as List).join(', ')),
      F('required', 'Required'.tr, kind: K.flag, initial: cur['required']),
      F('enabled', 'Show on form'.tr, kind: K.flag, initial: cur['enabled']),
    ]);
    if (v == null || !mounted) return;
    final item = {
      'id': '${v['id']}'.trim(),
      'label': '${v['label']}'.trim(),
      'field_type': v['field_type'] ?? 'text',
      'options': '${v['options'] ?? ''}'.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
      'required': v['required'] == true,
      'enabled': v['enabled'] == true,
    };
    setState(() {
      if (index != null) {
        _fields[index] = item;
      } else {
        _fields.add(item);
      }
    });
    final api = AppScope.of(context).session.api;
    await guard(context, () async => api.putJson('/site/form-fields', {'fields': _fields}), done: 'Form fields saved'.tr);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Enquiry form'.tr,
        fab: FloatingActionButton(onPressed: () => _edit(), child: const Icon(Icons.add)),
        body: Loader<List>(
          load: (api) async => (await api.getJson('/site/form-fields') as List?) ?? [],
          builder: (c, data, reload) {
            _hydrate(data);
            return ListView(padding: const EdgeInsets.all(16), children: [
              hint('Custom fields shown on the storefront Custom Orders enquiry form.'.tr),
              gap(12),
              for (var i = 0; i < _fields.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: '${_fields[i]['label']}',
                    lines: ['${_fields[i]['field_type']} · ${_fields[i]['enabled'] == true ? 'Shown' : 'Hidden'}'],
                    onTap: () => _edit(i),
                  ),
                ),
            ]);
          },
        ),
      );
}

class PluginsManagerPage extends StatefulWidget {
  const PluginsManagerPage({super.key});
  @override
  State<PluginsManagerPage> createState() => _PluginsManagerPageState();
}

class _PluginsManagerPageState extends State<PluginsManagerPage> {
  bool _loaded = false;
  bool _custom = true;
  bool _reviews = true;
  bool _wa = true;
  bool _promos = true;
  bool _enqHook = true;
  bool _ordHook = true;
  final _webhook = TextEditingController();

  @override
  void dispose() {
    _webhook.dispose();
    super.dispose();
  }

  void _hydrate(Map d) {
    if (_loaded) return;
    _custom = d['enable_custom_orders'] != false;
    _reviews = d['enable_reviews'] != false;
    _wa = d['enable_whatsapp_button'] != false;
    _promos = d['enable_promo_codes'] != false;
    _enqHook = d['notify_on_enquiry'] != false;
    _ordHook = d['notify_on_order'] != false;
    _webhook.text = '${d['webhook_url'] ?? ''}';
    _loaded = true;
  }

  Future<void> _save() async {
    final api = AppScope.of(context).session.api;
    await guard(
      context,
      () async => api.putJson('/site/plugins', {
        'enable_custom_orders': _custom,
        'enable_reviews': _reviews,
        'enable_whatsapp_button': _wa,
        'enable_promo_codes': _promos,
        'notify_on_enquiry': _enqHook,
        'notify_on_order': _ordHook,
        'webhook_url': _webhook.text.trim(),
      }),
      done: 'Plugins saved'.tr,
    );
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Plugins & toggles'.tr,
        body: Loader<Map>(
          load: (api) async => (await api.getJson('/site/plugins') as Map?) ?? {},
          builder: (c, data, reload) {
            _hydrate(data);
            return ListView(padding: const EdgeInsets.all(16), children: [
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Custom orders'.tr), value: _custom, onChanged: (v) => setState(() => _custom = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Customer reviews'.tr), value: _reviews, onChanged: (v) => setState(() => _reviews = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('WhatsApp button'.tr), value: _wa, onChanged: (v) => setState(() => _wa = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Promo codes'.tr), value: _promos, onChanged: (v) => setState(() => _promos = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Webhook on new enquiry'.tr), value: _enqHook, onChanged: (v) => setState(() => _enqHook = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Webhook on new order'.tr), value: _ordHook, onChanged: (v) => setState(() => _ordHook = v)),
              gap(8),
              TextField(controller: _webhook, decoration: InputDecoration(labelText: 'Webhook URL (optional)'.tr, border: const OutlineInputBorder())),
              gap(14),
              FilledButton(onPressed: _save, child: Text('Save'.tr)),
            ]);
          },
        ),
      );
}

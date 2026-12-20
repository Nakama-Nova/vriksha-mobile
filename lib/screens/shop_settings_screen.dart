import 'package:flutter/material.dart';

import '../kit.dart';
import '../api.dart';
import '../lang.dart';

// The shop's own choices, filled in here instead of written into the programs. The same groups
// and fields as the desktop's Shop settings. Kinds: text, number, check, lines, pincodes, states, trust.
class _Field {
  const _Field(this.key, this.label, this.kind, [this.hint = '']);
  final String key, label, kind, hint;
}

class _Group {
  const _Group(this.id, this.title, this.note, this.fields);
  final String id, title, note;
  final List<_Field> fields;
}

const _groups = <_Group>[
  _Group('website', 'Delivery and website', 'What the website says and where you deliver.', [
    _Field('delivery_pincodes', 'Delivery pincodes', 'pincodes',
        'Whole pincodes, or their first digits for an area (517 covers 517000 to 517999). Empty: deliver anywhere.'),
    _Field('announcement_default', 'Usual top line', 'text', 'Shown when no announcement is running. Empty: the website\'s own line.'),
    _Field('trust_points', 'Four reasons to buy', 'trust', 'Leave all eight boxes empty to keep the website\'s own.'),
  ]),
  _Group('policy', 'Policy promises', 'These are promises to buyers. The website\'s policy pages quote them.', [
    _Field('report_within_hours', 'Report damage within (hours)', 'number'),
    _Field('refund_within_days', 'Refund paid within (working days)', 'number'),
    _Field('privacy_reply_days', 'Answer a privacy request within (days)', 'number', 'The law allows 90 at most.'),
  ]),
  _Group('payments', 'Payments', 'Used on the website, in order emails and on every computer\'s counter.', [
    _Field('upi_id', 'Shop UPI ID', 'text', 'shopname@bank'),
    _Field('upi_name', 'Shown as', 'text', 'The name the buyer sees when paying.'),
    _Field('pay_phone', 'Number buyers call', 'text'),
    _Field('min_online_payment', 'Smallest online payment (Rs)', 'number', 'Or the whole balance, when that is smaller.'),
  ]),
  _Group('shop', 'Shop details', 'Name, address, phone, email and GSTIN are in Letters, under Letterhead.', [
    _Field('whatsapp', 'WhatsApp number', 'text', 'With the country code, or 10 digits for India.'),
  ]),
  _Group('quotation', 'Quotations', 'Used when nothing else is typed on a quotation.', [
    _Field('valid_days', 'Holds for (days)', 'number'),
    _Field('terms', 'Standard terms', 'lines', 'One per line.'),
  ]),
  _Group('hr_letters', 'HR letters', 'Used on new offer letters.', [
    _Field('probation_months', 'Probation (months)', 'number'),
    _Field('offer_terms', 'Offer letter terms', 'lines', 'One per line.'),
  ]),
  _Group('alerts', 'Alerts and limits', 'Who is told, and the ceilings that protect the shop.', [
    _Field('alert_email', 'Send alerts to', 'text'),
    _Field('order_emails_enabled', 'Email buyers about their orders', 'check'),
    _Field('sms_daily_limit', 'SMS codes a day, at most', 'number'),
    _Field('code_email_daily_limit', 'Sign-in code emails a day, at most', 'number'),
    _Field('budget_warn_percent', 'Warn when a budget is used up to (%)', 'number'),
    _Field('eway_between_states', 'E-way bill above (Rs), between states', 'number', 'Your accountant confirms these.'),
    _Field('eway_state_limits', 'States with their own limit inside', 'states', 'One per line: state code: rupees, such as 27: 100000'),
  ]),
];

class ShopSettingsScreen extends StatefulWidget {
  const ShopSettingsScreen({super.key});
  @override
  State<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends State<ShopSettingsScreen> {
  int _gen = 0;

  /// What the form shows for a stored value.
  static Object? _shown(_Field f, Object? v) => switch (f.kind) {
        'lines' => ((v as List?) ?? const []).join('\n'),
        'pincodes' => ((v as List?) ?? const []).join(' '),
        'states' => [for (final e in ((v as Map?) ?? const {}).entries) '${e.key}: ${e.value}'].join('\n'),
        _ => v,
      };

  /// What the server takes for a typed value, or a sentence saying what is wrong.
  static (Object?, String?) _stored(_Field f, Object? v) {
    final t = '${v ?? ''}'.trim();
    switch (f.kind) {
      case 'check':
        return (v == true, null);
      case 'lines':
        return (t.isEmpty ? null : [for (final l in t.split('\n')) if (l.trim().isNotEmpty) l.trim()], null);
      case 'pincodes':
        return (t.isEmpty ? null : t.replaceAll(',', ' ').split(RegExp(r'\s+')), null);
      case 'states':
        final out = <String, int>{};
        for (final l in t.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty)) {
          final i = l.indexOf(':');
          final code = i < 0 ? '' : l.substring(0, i).trim(), rupees = i < 0 ? '' : l.substring(i + 1).trim();
          if (int.tryParse(code) == null || int.tryParse(rupees) == null) {
            return (null, '{0}: write each line as  state code: rupees'.trf([f.label.tr]));
          }
          out[code.padLeft(2, '0')] = int.parse(rupees);
        }
        return (out, null);
      case 'number':
        if (t.isEmpty) return (null, null);
        final n = int.tryParse(t.split('.').first);
        return n == null || n < 0 ? (null, '{0}: enter a whole number'.trf([f.label.tr])) : (n, null);
      default:
        return (t.isEmpty ? null : t, null);
    }
  }

  Future<void> _edit(_Group g, Map values) async {
    final trust = (values['trust_points'] as List?) ?? const [];
    final start = <String, Object?>{};
    for (final f in g.fields) {
      if (f.kind == 'trust') {
        for (var i = 0; i < 4; i++) {
          final p = i < trust.length ? trust[i] as Map : const {};
          start['trust_t$i'] = p['title'];
          start['trust_x$i'] = p['text'];
        }
      } else {
        start[f.key] = _shown(f, values[f.key]);
      }
    }
    final saved = await formUntilSaved(
      context,
      g.title.tr,
      start,
      (v) => [
        for (final f in g.fields)
          if (f.kind == 'trust')
            for (var i = 0; i < 4; i++) ...[
              F('trust_t$i', '{0} {1}: title'.trf([f.label.tr, i + 1]), initial: v['trust_t$i']),
              F('trust_x$i', '{0} {1}: words'.trf([f.label.tr, i + 1]), initial: v['trust_x$i']),
            ]
          else
            F(f.key, f.label.tr,
                kind: switch (f.kind) {
                  'check' => K.flag,
                  'lines' || 'pincodes' || 'states' => K.multiline,
                  _ => K.text,
                },
                initial: v[f.key],
                hint: f.hint.isEmpty ? null : f.hint.tr),
      ],
      (api, v) async {
        final body = <String, Object?>{};
        for (final f in g.fields) {
          if (f.kind == 'trust') {
            final pts = [for (var i = 0; i < 4; i++) ('${v['trust_t$i'] ?? ''}'.trim(), '${v['trust_x$i'] ?? ''}'.trim())];
            if (pts.every((p) => p.$1.isEmpty && p.$2.isEmpty)) {
              if (trust.isNotEmpty) body[f.key] = null;
            } else if (pts.any((p) => p.$1.isEmpty || p.$2.isEmpty)) {
              throw ApiException(422, '{0}: fill in all four, or leave all empty'.trf([f.label.tr]));
            } else {
              body[f.key] = [for (final p in pts) {'title': p.$1, 'text': p.$2}];
            }
            continue;
          }
          final (val, err) = _stored(f, v[f.key]);
          if (err != null) throw ApiException(422, err);
          final (before, _) = _stored(f, start[f.key]);
          if ('$val' != '$before') body[f.key] = val;
        }
        if (body.isEmpty) return true;
        await api.putJson('/settings/${g.id}', body);
        return true;
      },
    );
    if (saved && mounted) setState(() => _gen++);
  }

  /// What the SMS company gave: the web address, sender name and the approved wording. The key is typed by
  /// the owner and never read back; leave it empty to keep the one saved.
  Future<void> _sms() async {
    final api = AppScope.of(context).session.api;
    Map cur = {};
    if (!await guard(context, () async => cur = await api.getJson('/sms/settings') as Map) || !mounted) return;
    final saved = await formUntilSaved(
      context,
      'SMS codes'.tr,
      {'enabled': cur['enabled'] == true, 'api_url': cur['api_url'], 'sender_id': cur['sender_id'], 'entity_id': cur['entity_id'], 'template_id': cur['template_id'], 'otp_template': cur['otp_template']},
      (v) => [
        F('enabled', 'Send sign-in codes by SMS'.tr, kind: K.flag, initial: v['enabled']),
        F('api_url', 'Web address from the SMS company'.tr, initial: v['api_url']),
        F('api_secret', cur['has_api_key'] == true ? 'Key (empty keeps the saved one)'.tr : 'Key'.tr, kind: K.password),
        F('sender_id', 'Sender name (up to 11 letters)'.tr, initial: v['sender_id']),
        F('entity_id', 'Entity ID'.tr, initial: v['entity_id']),
        F('template_id', 'Template ID'.tr, initial: v['template_id']),
        F('otp_template', 'Approved message'.tr, kind: K.multiline, initial: v['otp_template']),
      ],
      (api, v) async {
        final body = {for (final e in v.entries) if (e.key != 'api_secret' || '${e.value ?? ''}'.isNotEmpty) e.key: e.value};
        await api.putJson('/sms/settings', body);
        return true;
      },
    );
    if (!saved || !mounted) return;
    final t = await showForm(context, 'Send a test message?'.tr, [F('phone', 'Mobile number'.tr, required: true)],
        ok: 'Send'.tr, about: 'Sends the approved message with the code 123456.'.tr);
    if (t == null || !mounted) return;
    Map reply = {};
    if (await guard(context, () async => reply = await api.postJson('/sms/test', {'phone': t['phone']}) as Map) && mounted) {
      snack(context, 'The SMS company said: {0}'.trf(['${reply['reply']}']));
    }
  }

  /// Razorpay: the owner types the keys; they are never read back.
  Future<void> _razorpay() async {
    final api = AppScope.of(context).session.api;
    Map cur = {};
    if (!await guard(context, () async => cur = await api.getJson('/online-payments/settings') as Map) || !mounted) return;
    await formUntilSaved(
      context,
      'Online payments'.tr,
      {'enabled': cur['enabled'] == true, 'key_id': cur['key_id']},
      (v) => [
        F('enabled', 'Take payments online'.tr, kind: K.flag, initial: v['enabled']),
        F('key_id', 'Key ID (starts rzp_)'.tr, initial: v['key_id']),
        F('key_secret', cur['has_key_secret'] == true ? 'Key secret (empty keeps the saved one)'.tr : 'Key secret'.tr, kind: K.password),
        F('webhook_secret', cur['has_webhook_secret'] == true ? 'Webhook secret (empty keeps the saved one)'.tr : 'Webhook secret'.tr, kind: K.password),
      ],
      (api, v) async {
        final body = {for (final e in v.entries) if (!{'key_secret', 'webhook_secret'}.contains(e.key) || '${e.value ?? ''}'.isNotEmpty) e.key: e.value};
        await api.putJson('/online-payments/settings', body);
        return true;
      },
      about: '${cur['test_mode'] == true ? 'Test mode.'.tr : 'Live mode.'.tr} ${'Webhook address: {0}'.trf(['${cur['webhook_url'] ?? ''}'])}',
    );
  }

  Future<void> _original(_Group g) async {
    if (!await confirm(context, 'Use the original values?'.tr, 'Everything in {0} goes back to what the program had.'.trf([g.title.tr])) || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.putJson('/settings/${g.id}', {for (final f in g.fields) f.key: null}), done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Shop settings'.tr,
        body: Loader<Map>(
          key: ValueKey(_gen),
          load: (api) async => (await api.getJson('/settings') as Map?) ?? {},
          builder: (c, data, reload) {
            final mine = [for (final g in _groups) if ((data[g.id] as Map?)?['can_edit'] == true) g];
            return ListView(padding: const EdgeInsets.all(16), children: [
              hint('The shop\'s own choices, filled in here instead of written into the programs.'.tr),
              gap(12),
              if (mine.isEmpty &&
                  !AppScope.of(context).session.can('system:sms:manage') &&
                  !AppScope.of(context).session.can('sales:online_payments:manage'))
                hint('Nothing here is yours to change.'.tr),
              if (AppScope.of(context).session.can('system:sms:manage'))
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: RowCard(title: 'SMS codes'.tr, lines: ['The SMS company\'s details and a test message'.tr], onTap: _sms)),
              if (AppScope.of(context).session.can('sales:online_payments:manage'))
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: RowCard(title: 'Online payments'.tr, lines: ['Razorpay keys'.tr], onTap: _razorpay)),
              for (final g in mine)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: g.title.tr,
                    lines: [g.note.tr],
                    onTap: () => actionSheet(context, g.title.tr, [
                      ('Change'.tr, () => _edit(g, ((data[g.id] as Map)['values'] as Map?) ?? {})),
                      ('Use the original values'.tr, () => _original(g)),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}

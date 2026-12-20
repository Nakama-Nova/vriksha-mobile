import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'budgets_screen.dart' show periodLabel;
import 'places_screen.dart' show qtyText, shopStates;
import '../lang.dart';

const _write = 'statutory:structure:write';
const _ratesWrite = 'statutory:rates:write'; // change the figures themselves (the owner)

String get _notice => 'Check the rates with your accountant before using these figures for real pay (see “Rates”). '
    'Income tax (TDS), gratuity and bonus are not worked out yet, and nothing here pays anyone.'.tr;
String get _partTimeNote => 'Part-time: PF and ESI are left switched off for a new structure. Check this with your accountant: '
    'the PF and ESI laws can cover part-time and casual workers once the business has enough employees.'.tr;

Map<String, String> get rateLabels => {
  'pf.employee_pct': 'PF, employee share (% of PF wage)'.tr,
  'pf.employer_total_pct': 'PF, employer share (% of PF wage)'.tr,
  'pf.eps_pct': 'PF pension share (% of the capped wage)'.tr,
  'pf.edli_pct': 'EDLI (% of the capped wage)'.tr,
  'pf.admin_pct': 'PF administration (% of PF wage)'.tr,
  'pf.wage_ceiling': 'PF wage ceiling (monthly)'.tr,
  'esi.employee_pct': 'ESI, employee share (% of gross)'.tr,
  'esi.employer_pct': 'ESI, employer share (% of gross)'.tr,
  'esi.wage_ceiling': 'ESI applies up to a monthly gross of'.tr,
};
const _rateUsual = {
  'pf.employee_pct': '12 or 10',
  'pf.employer_total_pct': '12 or 10',
  'pf.eps_pct': '8.33',
  'pf.edli_pct': '0.5',
  'pf.admin_pct': '0.5',
  'pf.wage_ceiling': '25000 or 15000',
  'esi.employee_pct': '0.75',
  'esi.employer_pct': '3.25',
  'esi.wage_ceiling': '21000',
};

/// This month and those around it, newest first, as (name, first day).
List<(String, Object?)> monthChoices(DateTime now, {int back = 23, int ahead = 1}) => [
      for (var i = ahead; i >= -back; i--)
        (periodLabel('month', isoDate(DateTime(now.year, now.month + i))), isoDate(DateTime(now.year, now.month + i))),
    ];

String _thisMonth() => isoDate(DateTime(DateTime.now().year, DateTime.now().month));

// ---- the salary structure -------------------------------------------------

List<(String, String)> get _parts => [
  ('basic', 'Basic'.tr),
  ('da', 'Dearness allowance'.tr),
  ('hra', 'House rent allowance'.tr),
  ('other_allowance', 'Other allowance'.tr),
];

num structureTotal(Map r) => _parts.fold<num>(0, (a, p) => a + numOf(r[p.$1]));

/// The monthly salary on the staff form, when that is how this person is paid.
num? monthlyPay(Map person) =>
    person['pay_type'] == 'monthly' && numOf(person['pay_amount']) > 0 ? numOf(person['pay_amount']) : null;

/// Half as basic (the PF wage should be at least half of pay), the rest as other allowance.
Map<String, Object?> staffSplit(num pay) {
  final paise = (pay * 100).round();
  final basic = (paise / 2).round();
  return {
    'basic': (basic / 100).toStringAsFixed(2),
    'da': '0',
    'hra': '0',
    'other_allowance': ((paise - basic) / 100).toStringAsFixed(2),
  };
}

/// What the structure form starts with: the current one, else a new one from where they work
/// and from the staff form's monthly pay.
Map<String, Object?> structureStart(List<Map> rows, Map person, Object? homeState) {
  final cur = rows.firstOrNull;
  final partTime = person['employment'] == 'part_time';
  final pay = monthlyPay(person);
  return {
    for (final p in _parts) p.$1: cur?[p.$1],
    'pf_applicable': cur?['pf_applicable'] ?? !partTime,
    'pf_on_full_wage': cur?['pf_on_full_wage'] ?? false,
    'esi_applicable': cur?['esi_applicable'] ?? !partTime,
    'pt_state': cur == null ? homeState : cur['pt_state'],
    if (cur == null && pay != null) ...staffSplit(pay),
  };
}

List<F> _structureFields(Map<String, Object?> v, List<String> ptStates) {
  final state = v['pt_state'] as String?;
  return [
    for (final p in _parts) F(p.$1, p.$2, kind: K.money, initial: v[p.$1]),
    F('pf_applicable', 'PF applies'.tr, kind: K.flag, initial: v['pf_applicable']),
    F('pf_on_full_wage', 'PF on the full basic + DA (not capped at the ceiling)'.tr, kind: K.flag, initial: v['pf_on_full_wage']),
    F('esi_applicable', 'ESI applies (when the monthly gross is within the limit)'.tr, kind: K.flag, initial: v['esi_applicable']),
    F('pt_state', 'Professional tax'.tr, kind: K.choice, initial: state, choices: [
      ('None (no professional tax)'.tr, null),
      for (final s in {...ptStates, ?state}) (s, s),
    ]),
    F('effective_from', 'From'.tr, kind: K.date, initial: v['effective_from']),
  ];
}

String? structureProblem(Map<String, Object?> v) =>
    _parts.any((p) => numOf(v[p.$1]) < 0) ? 'Amounts cannot be negative.'.tr : null;

/// What PUT /statutory/structure takes.
Map<String, Object?> structureBody(Map<String, Object?> v) => {
      for (final p in _parts) p.$1: numOf(v[p.$1]).toStringAsFixed(2),
      'pf_applicable': v['pf_applicable'] == true,
      'pf_on_full_wage': v['pf_on_full_wage'] == true && v['pf_applicable'] == true,
      'esi_applicable': v['esi_applicable'] == true,
      'pt_state': v['pt_state'],
      'effective_from': v['effective_from'],
    };

// ---- a month's pay --------------------------------------------------------

/// (label, amount, bold) for the month's pay, top to bottom (the desktop's breakdown_rows).
List<(String, String, bool)> breakdownRows(Map p) {
  final e = p['earned'] as Map, pf = p['pf'] as Map, esi = p['esi'] as Map;
  String less(Object? v) => '- ${rupees(v)}';
  return [
    ('Paid for {0} of {1} days'.trf([qtyText(p['paid_days']), p['basis_days']]), '', true),
    for (final part in _parts) (part.$2, rupees(e[part.$1]), false),
    ('Gross pay'.tr, rupees(p['gross']), true),
    ('PF, employee (on {0})'.trf([rupees(pf['wage'])]), less(pf['employee']), false),
    ('ESI, employee{0}'.trf([esi['applies'] == true ? '' : ' (not applicable)'.tr]), less(esi['employee']), false),
    (
      'Professional tax{0}'.trf([p['pt_estimated'] == true ? " (half-yearly: estimated from this month's pay)".tr : '']),
      less(p['professional_tax']),
      false
    ),
    ('Income tax (TDS)'.tr, 'not worked out yet'.tr, false),
    ('Net pay'.tr, rupees(p['net_pay']), true),
    ('Employer pays on top'.tr, '', true),
    ('PF pension (EPS)'.tr, rupees(pf['employer_eps']), false),
    ('PF (EPF)'.tr, rupees(pf['employer_epf']), false),
    ('EDLI'.tr, rupees(pf['edli']), false),
    ('PF administration'.tr, rupees(pf['admin']), false),
    ('ESI, employer'.tr, rupees(esi['employer']), false),
    ('Cost to the business'.tr, rupees(p['employer_cost']), true),
  ];
}

String? monthProblem(Map<String, Object?> v) {
  final first = DateTime.parse('${v['month']}');
  final last = DateTime(first.year, first.month + 1, 0).day;
  final days = v['days'] as num?;
  return days != null && (days < 0 || days > last) ? 'Days paid: from 0 to {0}.'.trf([last]) : null;
}

// ---- joining details ------------------------------------------------------

List<(String, Object?)> get _genders => <(String, Object?)>[('Not set'.tr, null), ('Female'.tr, 'female'), ('Male'.tr, 'male'), ('Other'.tr, 'other')];
List<(String, Object?)> get _marital => <(String, Object?)>[
  ('Not set'.tr, null), ('Single'.tr, 'single'), ('Married'.tr, 'married'), ('Widowed'.tr, 'widowed'), ('Divorced'.tr, 'divorced'),
];
List<(String, String, K)> get _details => <(String, String, K)>[
  ('date_of_birth', 'Date of birth'.tr, K.optDate),
  ('gender', 'Gender'.tr, K.choice),
  ('father_or_spouse', "Father's or spouse's name".tr, K.text),
  ('marital_status', 'Marital status'.tr, K.choice),
  ('aadhaar_last4', 'Aadhaar: last 4 digits only'.tr, K.text),
  ('pan', 'PAN'.tr, K.text),
  ('uan', 'PF number (UAN), if they have one'.tr, K.text),
  ('esi_number', 'ESI number, if they have one'.tr, K.text),
  ('bank_account_number', 'Bank account number'.tr, K.text),
  ('ifsc', 'IFSC'.tr, K.text),
  ('nominee_name', 'Nominee'.tr, K.text),
  ('nominee_relation', "Nominee's relation".tr, K.text),
  ('nominee_date_of_birth', "Nominee's date of birth".tr, K.optDate),
];
// the server's own rules, checked here so the answer names the field
Map<String, (String, String)> get _shapes => {
  'aadhaar_last4': (r'^\d{4}$', 'Aadhaar: give only the last 4 digits.'.tr),
  'pan': (r'^[A-Z]{5}\d{4}[A-Z]$', 'PAN looks like ABCDE1234F.'.tr),
  'uan': (r'^\d{12}$', 'The PF number (UAN) is 12 digits.'.tr),
  'esi_number': (r'^\d{10,17}$', 'The ESI number is 10 to 17 digits.'.tr),
  'bank_account_number': (r'^\d{6,20}$', 'The bank account number is 6 to 20 digits.'.tr),
  'ifsc': (r'^[A-Z]{4}0[A-Z0-9]{6}$', 'IFSC looks like SBIN0001234.'.tr),
};

/// Puts PAN and IFSC in capitals and says what is wrong with the joining details, or null.
String? detailsProblem(Map<String, Object?> v) {
  for (final key in ['pan', 'ifsc']) {
    v[key] = (v[key] as String?)?.toUpperCase();
  }
  for (final s in _shapes.entries) {
    final text = v[s.key] as String?;
    if (text != null && !RegExp(s.value.$1).hasMatch(text)) return s.value.$2;
  }
  return null;
}

List<F> _detailFields(Map<String, Object?> v) => [
      for (final d in _details)
        F(d.$1, d.$2,
            kind: d.$3, initial: v[d.$1], choices: d.$1 == 'gender' ? _genders : (d.$1 == 'marital_status' ? _marital : const [])),
    ];

// ---- screens --------------------------------------------------------------

class _Data {
  _Data(this.people, this.ptStates, this.places);
  final List<Map> people, places;
  final List<String> ptStates;
}

String _name(Map u) => '${u['full_name'] ?? ''}'.isEmpty ? '${u['username']}' : '${u['full_name']}';

/// Statutory pay: pick a person, set what they earn each month, then work out a month with PF,
/// ESI and professional tax. It only calculates; nothing is paid from here. The desktop's screen.
class StatutoryScreen extends StatefulWidget {
  const StatutoryScreen({super.key});
  @override
  State<StatutoryScreen> createState() => _StatutoryScreenState();
}

class _StatutoryScreenState extends State<StatutoryScreen> {
  String _search = '';

  Future<_Data> _load(ApiClient api) async {
    Future<List<Map>> soft(String path) async {
      try {
        return ((await api.getJson(path)) as List).cast<Map>();
      } on ApiException {
        return const []; // an older server or no right: a structure can still be set
      }
    }

    final people = [
      for (final u in ((await api.getJson('/auth/')) as List).cast<Map>())
        if (u['is_active'] != false && u['role'] != 'owner') u // owners draw no pay
    ]..sort((a, b) => _name(a).toLowerCase().compareTo(_name(b).toLowerCase()));
    final states = [for (final s in await soft('/statutory/pt-states')) '${s['state']}'];
    // the built-in list if the server's cannot be read
    return _Data(people, states.isEmpty ? shopStates : states, await soft('/plant-units/'));
  }

  Object? _homeState(_Data d, Map person) {
    for (final p in d.places) {
      if (p['id'] == person['plant_unit_id']) return p['state'];
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Statutory pay'.tr,
        body: Loader<_Data>(
          load: _load,
          builder: (context, d, _) {
            final q = _search.trim().toLowerCase();
            final shown = [for (final u in d.people) if (_name(u).toLowerCase().contains(q)) u];
            return ListView(padding: const EdgeInsets.all(16), children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: brandGold.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Text(_notice, style: TextStyle(fontSize: 13)),
              ),
              gap(),
              Wrap(spacing: 8, children: [
                OutlinedButton(
                    onPressed: () => pushScoped(context, RatesScreen(ptStates: d.ptStates)), child: Text('Rates'.tr)),
                OutlinedButton(onPressed: () => pushScoped<void>(context, const MonthFilesPage()), child: Text('ESI and PF files'.tr)),
              ]),
              gap(),
              searchBox((v) => setState(() => _search = v), 'Find a person'.tr),
              gap(),
              if (shown.isEmpty) hint('No one to show.'.tr),
              for (final u in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RowCard(
                    title: _name(u),
                    lines: [
                      if (u['employment'] == 'part_time') 'Part-time'.tr,
                      if (monthlyPay(u) case final pay?) '{0} a month on the staff form'.trf([rupees(pay)]),
                    ],
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => pushScoped(
                        context, PersonPayScreen(person: u, ptStates: d.ptStates, homeState: _homeState(d, u))),
                  ),
                ),
            ]);
          },
        ),
      );
}

/// One person's salary structure, joining details and month's pay.
class PersonPayScreen extends StatefulWidget {
  const PersonPayScreen({super.key, required this.person, required this.ptStates, this.homeState});
  final Map person;
  final List<String> ptStates;
  final Object? homeState;
  @override
  State<PersonPayScreen> createState() => _PersonPayScreenState();
}

class _PersonPayScreenState extends State<PersonPayScreen> {
  int _gen = 0;
  Object get _id => widget.person['id'] as Object;
  bool get _partTime => widget.person['employment'] == 'part_time';

  Future<(List<Map>, Map?)> _load(ApiClient api) async {
    final may = AppScope.of(context).session.can(_write);
    final rows = ((await api.getJson('/statutory/structure/$_id')) as List).cast<Map>();
    Map? details;
    if (may && !_partTime) {
      try {
        details = await api.getJson('/statutory/details/$_id') as Map;
      } on ApiException {
        // an older server: no note
      }
    }
    return (rows, details);
  }

  Future<void> _structure(List<Map> rows, {bool fromStaff = false}) async {
    final pay = monthlyPay(widget.person);
    final split = pay != null && (fromStaff || rows.isEmpty);
    final saved = await formUntilSaved(
      context,
      'Salary structure'.tr,
      {...structureStart(rows, widget.person, widget.homeState), if (fromStaff && pay != null) ...staffSplit(pay)},
      (v) => _structureFields(v, widget.ptStates),
      (api, v) async {
        if (numOf(v['basic']) <= 0 && !await confirm(context, 'Salary structure'.tr, 'Basic is zero. Save it anyway?'.tr)) {
          return false;
        }
        await api.putJson('/statutory/structure/$_id', structureBody(v));
        return true;
      },
      about: split
          ? "Filled from the staff form's {0} a month: half as basic, the rest as other allowance. "
              'Check the split, then Save.'.trf([rupees(pay)])
          : (_partTime && rows.isEmpty ? _partTimeNote : null),
      check: structureProblem,
    );
    if (saved && mounted) setState(() => _gen++);
  }

  Future<void> _joining() async {
    final api = AppScope.of(context).session.api;
    Map? now;
    if (!await guard(context, () async => now = await api.getJson('/statutory/details/$_id') as Map) || !mounted) return;
    final saved = await formUntilSaved(
      context,
      'Joining details: {0}'.trf([_name(widget.person)]),
      Map<String, Object?>.from(now!),
      _detailFields,
      (api, v) async {
        await api.putJson('/statutory/details/$_id', v);
        return true;
      },
      about: 'What PF, ESI and tax papers need: PAN, bank, nominee and so on.'.tr,
      check: detailsProblem,
    );
    if (saved && mounted) setState(() => _gen++);
  }

  Future<void> _workOut() async {
    final v = await showForm(
        context,
        "Work out a month's pay".tr,
        [
          F('month', 'Month'.tr, kind: K.choice, initial: _thisMonth(), choices: monthChoices(DateTime.now())),
          F('days', 'Days paid'.tr, kind: K.number, hint: 'Leave empty to take them from attendance'.tr),
        ],
        ok: 'Work out the month'.tr,
        check: monthProblem);
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    Map? p;
    await guard(context, () async {
      p = await api.getJson('/statutory/preview', {
        'user_id': '$_id',
        'month': '${v['month']}'.substring(0, 7),
        if (v['days'] != null) 'paid_days': '${v['days']}',
      }) as Map;
    });
    if (p == null || !mounted) return;
    await infoSheet(context, '${_name(widget.person)} · ${periodLabel('month', v['month'])}', [
      for (final r in breakdownRows(p!))
        r.$3
            ? Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(child: Text(r.$1, style: const TextStyle(fontWeight: FontWeight.w700))),
                  Text(r.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
              )
            : kv(r.$1, r.$2),
    ]);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: _name(widget.person),
        subtitle: 'Statutory pay'.tr,
        body: Loader<(List<Map>, Map?)>(
          key: ValueKey(_gen),
          load: _load,
          builder: (context, data, _) {
            final (rows, details) = data;
            final may = AppScope.of(context).session.can(_write);
            final cur = rows.firstOrNull;
            final pay = monthlyPay(widget.person);
            final missing = (details?['missing'] as List? ?? const []).join(', ');
            return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
              heading('Salary structure'.tr),
              if (cur == null)
                Text('No salary structure yet.'.tr)
              else ...[
                for (final p in _parts) kv(p.$2, rupees(cur[p.$1])),
                kv('PF'.tr, cur['pf_applicable'] != true ? 'No'.tr : (cur['pf_on_full_wage'] == true ? 'On the full wage'.tr : 'Yes'.tr)),
                kv('ESI'.tr, cur['esi_applicable'] == true ? 'Yes'.tr : 'No'.tr),
                kv('Professional tax'.tr, '${cur['pt_state'] ?? 'None'.tr}'),
                kv('From'.tr, showDate(cur['effective_from'])),
                gap(6),
                hint('Structures: {0}'.trf([rows.take(4).map((r) => 'from {0}: {1}'.trf([showDate(r['effective_from']), rupees(structureTotal(r))])).join(', ')])),
              ],
              if (cur != null && pay != null && (structureTotal(cur) - pay).abs() >= 0.005) ...[
                gap(),
                Text('The staff form says {0} a month, but this structure totals {1}.'.trf([rupees(pay), rupees(structureTotal(cur))]),
                    style: const TextStyle(color: badRed)),
                if (may)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                        onPressed: () => _structure(rows, fromStaff: true), child: Text("Use the staff form's pay".tr)),
                  ),
              ],
              if (_partTime) ...[gap(), hint(_partTimeNote)],
              if (may) ...[
                gap(12),
                FilledButton(onPressed: () => _structure(rows), child: Text(cur == null ? 'Set structure'.tr : 'Change structure'.tr)),
                gap(),
                OutlinedButton(onPressed: _joining, child: Text('Joining details'.tr)),
                if (missing.isNotEmpty) ...[gap(6), Text('Still needed from them: {0}.'.trf([missing]), style: const TextStyle(color: badRed))],
              ],
              heading("A month's pay".tr),
              OutlinedButton(onPressed: _workOut, child: Text('Work out a month'.tr)),
            ]);
          },
        ),
      );
}

// ---- rates ----------------------------------------------------------------

/// ({key: new figure} for those that differ, null) or the reason they cannot be saved.
(Map<String, String>, String?) rateChanges(List<Map> rows, Map<String, Object?> v) {
  final out = <String, String>{};
  for (final r in rows) {
    final key = '${r['key']}';
    final label = rateLabels[key] ?? key;
    final text = '${v[key] ?? ''}'.trim();
    final n = num.tryParse(text);
    if (n == null) return (const {}, '{0}: type a number.'.trf([label]));
    if (!n.isFinite || n < 0 || (key.endsWith('_pct') && n > 100)) return (const {}, '{0}: that figure is out of range.'.trf([label]));
    if (n != numOf(r['value'])) out[key] = text;
  }
  return (out, out.isEmpty ? 'Nothing has been changed.'.tr : null);
}

/// The statutory rates in force today; the owner can change them and the professional tax tables.
class RatesScreen extends StatefulWidget {
  const RatesScreen({super.key, required this.ptStates});
  final List<String> ptStates;
  @override
  State<RatesScreen> createState() => _RatesScreenState();
}

class _RatesScreenState extends State<RatesScreen> {
  int _gen = 0;

  Future<void> _change(List<Map> rows) async {
    final saved = await formUntilSaved(
      context,
      'Change the rates'.tr,
      {'from': _thisMonth()},
      (v) => [
        for (final r in rows)
          F('${r['key']}', rateLabels['${r['key']}'] ?? '${r['key']}',
              kind: K.number,
              initial: v['${r['key']}'] ?? qtyText(r['value']),
              hint: _rateUsual['${r['key']}'] == null ? null : 'Usual: {0}'.trf([_rateUsual['${r['key']}']!.tr])),
        F('from', 'Changes apply from'.tr, kind: K.choice, initial: v['from'], choices: monthChoices(DateTime.now(), back: 12, ahead: 12)),
      ],
      (api, v) async {
        await api.putJson('/statutory/rates', {'from_date': v['from'], 'rates': rateChanges(rows, v).$1});
        return true;
      },
      about: 'Earlier months keep the old figure.'.tr,
      check: (v) => rateChanges(rows, v).$2,
    );
    if (saved && mounted) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Statutory rates'.tr,
        subtitle: 'In force today'.tr,
        body: Loader<List<Map>>(
          key: ValueKey(_gen),
          load: (api) async => ((await api.getJson('/statutory/rates')) as List).cast<Map>(),
          builder: (context, rows, _) {
            final owner = AppScope.of(context).session.can(_ratesWrite);
            return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
              hint(owner
                  ? 'Changes apply from the month you choose. Earlier months keep the old figure.'.tr
                  : 'These come from the server. Only the owner can change them; an old month always recomputes with the figure it used.'.tr),
              gap(12),
              for (final r in rows) kv(rateLabels['${r['key']}'] ?? '${r['key']}', qtyText(r['value'])),
              if (owner) ...[
                gap(16),
                FilledButton(onPressed: () => _change(rows), child: Text('Change figures'.tr)),
                gap(),
                OutlinedButton(
                    onPressed: () => pushScoped(context, PtSlabsScreen(states: widget.ptStates)),
                    child: Text('Professional tax tables'.tr)),
              ],
            ]);
          },
        ),
      );
}

// ---- professional tax tables ----------------------------------------------

/// (words, months the tax covers, months it is taken in; null: choose them).
List<(String, int, List<int>?)> get slabSchedules => <(String, int, List<int>?)>[
  ('Every month'.tr, 1, <int>[]),
  ('Half-yearly, taken in August and January'.tr, 6, [8, 1]),
  ('Half-yearly, taken in September and March'.tr, 6, [9, 3]),
  ('Half-yearly, other months'.tr, 6, null),
];

int scheduleIndex(int period, List<int> months) {
  final want = ([...months]..sort()).join(',');
  final i = slabSchedules.indexWhere((s) => s.$2 == period && s.$3 != null && ([...s.$3!]..sort()).join(',') == want);
  return i < 0 ? slabSchedules.length - 1 : i;
}

List<(String, String)> get _slabParts => [
  ('min_amount', 'Pay from'.tr),
  ('max_amount', 'Pay up to (empty: no limit)'.tr),
  ('amount', 'Tax'.tr),
  ('feb_amount', 'Tax in February (optional)'.tr),
];

String? slabProblem(Map<String, Object?> v) {
  if (v['min_amount'] == null || v['amount'] == null) return '“Pay from” and “Tax” are needed.'.tr;
  return _slabParts.any((p) => numOf(v[p.$1]) < 0) ? 'Amounts cannot be negative.'.tr : null;
}

/// A slab as the server takes it: amounts as text, an empty one as null.
Map<String, Object?> slabRow(Map v) => {for (final p in _slabParts) p.$1: v[p.$1] == null ? null : '${v[p.$1]}'};

/// A state's professional tax table. Saving replaces it from the 1st of the chosen month.
class PtSlabsScreen extends StatefulWidget {
  const PtSlabsScreen({super.key, required this.states});
  final List<String> states;
  @override
  State<PtSlabsScreen> createState() => _PtSlabsScreenState();
}

class _PtSlabsScreenState extends State<PtSlabsScreen> {
  late final List<String> _all = [...widget.states];
  late String _state = _all.first;
  List<Map<String, Object?>> _slabs = [];
  int _schedule = 0, _first = 8, _second = 1;
  String _from = _thisMonth();
  String _note = '';
  bool _started = false, _ready = false, _busy = false; // ready: the saved table has been read

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final state = _state;
    setState(() {
      _ready = false;
      _slabs = [];
      _note = 'Reading the saved table…'.tr;
    });
    try {
      final d = await AppScope.of(context).session.api.getJson('/statutory/pt-slabs', {'state': state}) as Map;
      if (!mounted || state != _state) return; // another state was picked meanwhile
      final slabs = [for (final s in (d['slabs'] as List? ?? const []).cast<Map>()) slabRow(s)];
      final months = [for (final m in d['collect_months'] as List? ?? const []) numOf(m).toInt()];
      final period = numOf(d['period_months'] ?? 1).toInt();
      setState(() {
        _ready = true;
        _slabs = slabs;
        _schedule = slabs.isEmpty ? 0 : scheduleIndex(period, months);
        if (months.length == 2) {
          _first = months[0];
          _second = months[1];
        }
        _note = slabs.isEmpty
            ? 'No table saved for {0} yet.'.trf([state])
            : "The saved table applies from {0} and is on {1} pay.".trf([showDate(d['from_date']), period > 1 ? "half a year's".tr : "a month's".tr]);
      });
    } on ApiException catch (e) {
      if (mounted && state == _state) setState(() => _note = e.message);
    }
  }

  Future<void> _otherState() async {
    final v = await showForm(context, 'Another state'.tr, [F('state', 'State'.tr)],
        ok: 'Show'.tr, check: (v) => '${v['state'] ?? ''}'.trim().length < 2 ? 'Type the state.'.tr : null);
    if (v == null || !mounted) return;
    final name = '${v['state']}';
    if (!_all.contains(name)) _all.add(name);
    _state = name;
    await _load();
  }

  Future<void> _slab([int? at]) async {
    final old = at == null ? const <String, Object?>{} : _slabs[at];
    final v = await showForm(context, at == null ? 'Add slab'.tr : 'Change slab'.tr,
        [for (final p in _slabParts) F(p.$1, p.$2, kind: K.number, initial: old[p.$1])],
        ok: 'Done'.tr, check: slabProblem);
    if (v == null || !mounted) return;
    setState(() {
      if (at == null) {
        _slabs.add(slabRow(v));
      } else {
        _slabs[at] = slabRow(v);
      }
      _slabs.sort((a, b) => numOf(a['min_amount']).compareTo(numOf(b['min_amount'])));
    });
  }

  Future<void> _save() async {
    if (_slabs.isEmpty) return snack(context, 'Add at least one slab.'.tr);
    final s = slabSchedules[_schedule];
    final api = AppScope.of(context).session.api;
    setState(() => _busy = true);
    final ok = await guard(
        context,
        () async => api.putJson('/statutory/pt-slabs', {
              'state': _state,
              'from_date': _from,
              'period_months': s.$2,
              'collect_months': s.$3 ?? [_first, _second],
              'slabs': _slabs,
            }),
        done: 'Saved'.tr);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  Widget _month(String label, int value, ValueChanged<int> pick) => DropdownButtonFormField<int>(isExpanded: true, 
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text('month {0}'.trf([m])))],
        onChanged: (v) => v == null ? null : setState(() => pick(v)),
      );

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Professional tax'.tr,
        body: ListView(padding: const EdgeInsets.all(16), children: [
          DropdownButtonFormField<String>(
            key: ValueKey(_state),
            initialValue: _state,
            isExpanded: true,
            decoration: InputDecoration(labelText: 'State'.tr),
            items: [for (final s in _all) DropdownMenuItem(value: s, child: Text(s))],
            onChanged: (v) {
              if (v == null || v == _state) return;
              _state = v;
              _load();
            },
          ),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _otherState, child: Text('Another state'.tr))),
          DropdownButtonFormField<int>(
            key: ValueKey('taken$_state$_schedule'),
            initialValue: _schedule,
            isExpanded: true,
            decoration: InputDecoration(labelText: 'Taken'.tr),
            items: [for (final (i, s) in slabSchedules.indexed) DropdownMenuItem(value: i, child: Text(s.$1, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => v == null ? null : setState(() => _schedule = v),
          ),
          if (slabSchedules[_schedule].$3 == null) ...[
            gap(),
            Row(key: ValueKey('months$_state$_ready'), children: [
              Expanded(child: _month('In'.tr, _first, (v) => _first = v)),
              const SizedBox(width: 10),
              Expanded(child: _month('And in'.tr, _second, (v) => _second = v)),
            ]),
          ],
          gap(),
          DropdownButtonFormField<Object?>(isExpanded: true, 
            initialValue: _from,
            decoration: InputDecoration(labelText: 'New table applies from'.tr),
            items: [
              for (final m in monthChoices(DateTime.now(), back: 12, ahead: 12)) DropdownMenuItem(value: m.$2, child: Text(m.$1))
            ],
            onChanged: (v) => _from = '$v',
          ),
          gap(),
          hint(_note),
          gap(),
          for (final (i, s) in _slabs.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: s['max_amount'] == null
                    ? '{0} and above'.trf([rupees(s['min_amount'])])
                    : '{0} to {1}'.trf([rupees(s['min_amount']), rupees(s['max_amount'])]),
                lines: [
                  'Tax {0}{1}'.trf([rupees(s['amount']), s['feb_amount'] == null ? '' : ' · February {0}'.trf([rupees(s['feb_amount'])])]),
                ],
                trailing: IconButton(
                    tooltip: 'Remove slab'.tr,
                    onPressed: () => setState(() => _slabs.removeAt(i)),
                    icon: const Icon(Icons.close, color: badRed)),
                onTap: () => _slab(i),
              ),
            ),
          OutlinedButton(onPressed: _ready ? () => _slab() : null, child: Text('Add slab'.tr)),
          gap(),
          FilledButton(onPressed: _ready && !_busy ? _save : null, child: Text('Save table'.tr)),
        ]),
      );
}


/// The month's ESI sheet and PF ECR file, with who is still missing a number.
class MonthFilesPage extends StatefulWidget {
  const MonthFilesPage({super.key});
  @override
  State<MonthFilesPage> createState() => _MonthFilesPageState();
}

class _MonthFilesPageState extends State<MonthFilesPage> {
  String _month = _thisMonth();

  @override
  Widget build(BuildContext context) => Screen(
        title: 'ESI and PF files'.tr,
        body: Loader<Map>(
          key: ValueKey(_month),
          load: (api) async => await api.getJson('/statutory/files', {'month': _month.substring(0, 7)}) as Map,
          builder: (c, f, reload) {
            Widget missing(String title, Object? names) {
              final list = (names as List? ?? const []).map((e) => '$e').toList();
              return list.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 8), child: Text('$title: ${list.join(', ')}', style: const TextStyle(color: badRed)));
            }
            return ListView(padding: const EdgeInsets.all(16), children: [
              DropdownButtonFormField<String>(
                initialValue: _month,
                items: [for (final m in monthChoices(DateTime.now(), back: 12, ahead: 0)) DropdownMenuItem(value: '${m.$2}', child: Text(m.$1))],
                onChanged: (v) => setState(() => _month = v ?? _month),
              ),
              gap(),
              heading('ESI'.tr),
              kv('People'.tr, '${f['esi_people']}'),
              kv('Wages'.tr, rupees(f['esi_wages'])),
              kv('Employee share'.tr, rupees(f['esi_employee'])),
              kv('Employer share'.tr, rupees(f['esi_employer'])),
              heading('PF'.tr),
              kv('People'.tr, '${f['pf_people']}'),
              kv('Employee share'.tr, rupees(f['pf_employee'])),
              kv('Employer share'.tr, rupees(f['pf_employer'])),
              missing('No ESI number'.tr, f['missing_esi_number']),
              missing('No UAN'.tr, f['missing_uan']),
              missing('No days marked'.tr, f['no_days_marked']),
              gap(),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton(
                    onPressed: () => shareFile(c, '/statutory/files/esi', 'ESI-${_month.substring(0, 7)}.csv', 'text/csv', query: {'month': _month.substring(0, 7)}),
                    child: Text('ESI sheet'.tr)),
                FilledButton(
                    onPressed: () => shareFile(c, '/statutory/files/pf', 'PF-ECR-${_month.substring(0, 7)}.txt', 'text/plain', query: {'month': _month.substring(0, 7)}),
                    child: Text('PF file'.tr)),
              ]),
              gap(),
              hint('Have your accountant check these files before they go to the ESIC and EPFO sites.'.tr),
            ]);
          },
        ),
      );
}

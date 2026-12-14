import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'demolition_agreement.dart';
import 'demolition_photos.dart';
import 'places_screen.dart' show qtyText;
import '../lang.dart';

const _write = 'demolition:building:write';
const _delete = 'demolition:building:delete';
const _money = 'demolition:money:write';

typedef Choices = List<(String, Object?)>;

// the desktop's lists, in its words
List<(String, Object?)> get clients => <(String, Object?)>[('Government'.tr, 'government'), ('Private'.tr, 'private')];
List<(String, Object?)> get _directions => <(String, Object?)>[('We pay for the building'.tr, 'we_pay'), ('They pay us to clear it'.tr, 'they_pay')];
List<(String, Object?)> get statuses => <(String, Object?)>[
  ('Quoting'.tr, 'quoting'), ('Won'.tr, 'won'), ('Working'.tr, 'working'), ('Cleared'.tr, 'cleared'), ('Closed'.tr, 'closed'), //
];
List<(String, Object?)> get _purposes => <(String, Object?)>[
  ('Contract price or fee'.tr, 'price'), ('Deposit (EMD)'.tr, 'deposit'), ('Deposit returned'.tr, 'deposit_refund'), //
];
List<(String, Object?)> get _methods => <(String, Object?)>[('Cash'.tr, 'cash'), ('UPI'.tr, 'upi'), ('Bank'.tr, 'bank'), ('Cheque'.tr, 'cheque')];
List<(String, Object?)> get _costKinds => <(String, Object?)>[
  ('Lorry load'.tr, 'load'), ('Machine'.tr, 'machine'), ('Permit'.tr, 'permit'), ('Fuel'.tr, 'fuel'), ('Food'.tr, 'food'), ('Other'.tr, 'other'), //
];
List<(String, Object?)> get _kinds => <(String, Object?)>[
  ('Simhadwaram'.tr, 'simhadwaram'), ('Door'.tr, 'door'), ('Window'.tr, 'window'), ('Beam'.tr, 'beam'), ('Log'.tr, 'log'), ('Plank'.tr, 'plank'),
  ('Carved work'.tr, 'carved'), ('Iron scrap'.tr, 'iron'), ('Wood scrap'.tr, 'wood_scrap'), ('Brick or stone'.tr, 'brick'), ('Other'.tr, 'other'),
];
List<(String, Object?)> get _woods => <(String, Object?)>[
  ('Not wood / not known'.tr, null), ('Burma teak'.tr, 'burma_teak'), ('Balharshah teak'.tr, 'balharshah_teak'),
  ('Country teak'.tr, 'country_teak'), ('Other wood'.tr, 'other'),
];
List<(String, Object?)> get _units => <(String, Object?)>[('Pieces'.tr, 'pc'), ('Cubic feet'.tr, 'cft'), ('Kg'.tr, 'kg'), ('Tonnes'.tr, 'ton'), ('Loads'.tr, 'load')];
List<(String, Object?)> get _states => <(String, Object?)>[
  ('At the site'.tr, 'at_site'), ('In the yard'.tr, 'in_yard'), ('Sold'.tr, 'sold'), ('Used by us'.tr, 'used'), ('Written off'.tr, 'written_off'), //
];
List<(String, Object?)> get _shownStates => <(String, Object?)>[..._states, ('In the timber depot'.tr, 'in_depot')]; // reached only by moving it there
const _unsold = ['at_site', 'in_yard'];
const _wooden = ['log', 'beam', 'plank'];
List<(String, Object?)> get saleBases => <(String, Object?)>[('—', null), ('By weight (weighbridge)'.tr, 'weight'), ('By the load'.tr, 'load'), ('By the piece'.tr, 'piece')];

String word(Choices choices, Object? value) {
  for (final c in choices) {
    if (c.$2 == value) return c.$1;
  }
  return '${value ?? ''}';
}

/// What an item fetched, with its bill and, for a weighbridge sale, the weight and slip.
String soldText(Map x) {
  if (x['sold_amount'] == null) return '';
  var text = '${rupees(x['sold_amount'])} (${x['sale_reference']})';
  if (x['weight_kg'] != null) {
    text += ', {0} kg{1}'.trf([qtyText(x['weight_kg']), x['weigh_slip'] == null ? '' : ' slip {0}'.trf([x['weigh_slip']])]);
  }
  return text;
}

String _foundName(Map x) => '${x['wood'] == null ? '' : '${word(_woods, x['wood'])} '}${word(_kinds, x['kind'])}';

/// The building's statement in a few lines: money, costs, what came out and the result.
String summary(Map s) {
  final m = s['money'] as Map, spent = s['spent'] as Map;
  final wePay = m['direction'] == 'we_pay';
  var money = 'Agreed ({0}) {1}, {2} '
      '{3} in {4} payment(s), still due {5}.'.trf([wePay ? 'we pay'.tr : 'they pay us'.tr, rupees(m['agreed']), wePay ? 'paid' : 'received', rupees(m['paid']), m['payments'], rupees(m['balance'])]);
  if (numOf(m['deposit_held']) != 0) money += ' Deposit to get back: {0}.'.trf([rupees(m['deposit_held'])]);
  final byKind = spent['by_kind'] as Map;
  final parts = [
    if (numOf(spent['labour']) != 0) 'coolies {0} ({1} days)'.trf([rupees(spent['labour']), qtyText(spent['labour_days'])]),
    for (final k in byKind.keys.map((k) => '$k').toList()..sort()) '${word(_costKinds, k).toLowerCase()} ${rupees(byKind[k])}',
  ];
  final got = [
    for (final g in (s['got'] as List).cast<Map>())
      '${g['wood'] == null ? '' : '${word(_woods, g['wood'])} '}${word(_kinds, g['kind']).toLowerCase()} ${qtyText(g['quantity'])} ${g['unit']}',
  ].join(', ');
  return [
    money,
    'Spent {0}{1}.'.trf([rupees(spent['total']), parts.isEmpty ? '' : ': ${parts.join(', ')}']),
    'Got: {0}.'.trf([got.isEmpty ? 'nothing listed yet'.tr : got]),
    'Sold {0}{1}, '
        'still unsold about {2}.'.trf([rupees(s['sold']), numOf(s['sold_tax']) != 0 ? ' (+ tax {0})'.trf([rupees(s['sold_tax'])]) : '', rupees(s['yard_estimate'])]),
    'Result so far: {0} in money, {1} counting what is unsold (an estimate).'.trf([rupees(s['cash_result']), rupees(s['result_with_yard'])]),
  ].join('\n');
}

// ---- forms (the desktop's fields) -------------------------------------------

F _choice(Map v, String key, String label, Choices choices, {bool required = false}) => F(key, label,
    kind: K.choice,
    choices: choices,
    required: required,
    initial: choices.any((c) => c.$2 == v[key]) ? v[key] : (choices.isEmpty ? null : choices.first.$2));

Choices _named(List<Map> rows) => [for (final r in rows) ('${r['name']}', r['id'])];

List<F> buildingFields(List<Map> places, [Map v = const {}]) => [
      F('name', 'Building'.tr, initial: v['name'], required: true),
      _choice(v, 'client_kind', 'Contract with'.tr, clients),
      F('client_name', 'Owner or department'.tr, initial: v['client_name']),
      F('contact', 'Phone'.tr, initial: v['contact']),
      F('address', 'Address'.tr, initial: v['address']),
      F('about', 'About the building'.tr, kind: K.multiline, initial: v['about']),
      F('order_no', 'Tender or work order no.'.tr, initial: v['order_no']),
      F('agreement_date', 'Agreed on'.tr, kind: K.optDate, initial: v['agreement_date']),
      F('deadline', 'To be cleared by'.tr, kind: K.optDate, initial: v['deadline']),
      _choice(v, 'direction', 'Who pays'.tr, _directions),
      F('agreed_amount', 'Agreed amount'.tr, kind: K.money, initial: v['agreed_amount']),
      _choice(v, 'status', 'Status'.tr, statuses),
      _choice(v, 'place_id', 'Managed from'.tr, _named(places), required: true),
      F('tax_note', 'Tax (what the accountant said)'.tr, initial: v['tax_note']),
      F('notes', 'Notes'.tr, initial: v['notes']),
    ];

List<F> _dueFields() => [
      F('due_date', 'Due on'.tr, kind: K.date),
      F('amount', 'Amount'.tr, kind: K.money, required: true),
      F('note', 'Note'.tr),
    ];

List<F> _paymentFields() => [
      F('paid_on', 'Date'.tr, kind: K.date),
      F('amount', 'Amount'.tr, kind: K.money, required: true),
      _choice(const {}, 'purpose', 'For'.tr, _purposes),
      _choice(const {}, 'method', 'By'.tr, _methods),
      F('reference', 'Reference'.tr),
    ];

List<F> _costFields() => [
      F('spent_on', 'Date'.tr, kind: K.date),
      _choice(const {}, 'kind', 'For'.tr, _costKinds),
      F('amount', 'Amount'.tr, kind: K.money, required: true),
      F('payee', 'Paid to'.tr),
      _choice(const {}, 'method', 'By'.tr, _methods),
      F('vehicle_no', 'Vehicle no. (a load)'.tr),
      F('trips', 'Trips'.tr),
      F('note', 'Note'.tr),
    ];

List<F> _foundFields([Map v = const {}]) => [
      _choice(v, 'kind', 'What'.tr, _kinds),
      _choice(v, 'wood', 'Wood'.tr, _woods),
      F('description', 'Description'.tr, initial: v['description']),
      F('quantity', 'Quantity'.tr, kind: K.number, required: true, initial: v['quantity'] == null ? null : qtyText(v['quantity'])),
      _choice(v, 'unit', 'Measured in'.tr, _units),
      F('estimated_value', 'Worth about'.tr, kind: K.money, initial: v['estimated_value']),
      _choice(v, 'state', 'Now'.tr, _states),
      F('sold_on', 'If sold: date'.tr, kind: K.optDate, initial: v['sold_on']),
      F('sold_amount', 'If sold: amount before tax'.tr, kind: K.money, initial: v['sold_amount']),
      F('sold_tax', 'If sold: tax'.tr, kind: K.money, initial: v['sold_tax']),
      F('buyer', 'If sold: buyer'.tr, initial: v['buyer']),
      F('sale_reference', 'If sold: bill or receipt no.'.tr, initial: v['sale_reference']),
      _choice(v, 'sale_basis', 'If sold: how'.tr, saleBases),
      F('weight_kg', 'If sold by weight: kg'.tr, kind: K.number, initial: v['weight_kg'] == null ? null : qtyText(v['weight_kg'])),
      F('weigh_slip', 'If sold by weight: weighbridge slip no.'.tr, initial: v['weigh_slip']),
    ];

List<F> _depotFields(List<Map> species, List<Map> grades, List<Map> places, Map v) => [
      _choice(v, 'species_id', 'Wood (species)'.tr, _named(species), required: true),
      _choice(v, 'grade_id', 'Grade'.tr, [('Not graded'.tr, null), ..._named(grades)]),
      _choice(v, 'form', 'Form'.tr, [('Sawn timber'.tr, 'sawn'), ('Log'.tr, 'log')]),
      F('pieces', 'Pieces'.tr, kind: K.number, required: true, initial: v['pieces']),
      F('length_ft', 'Length of one, feet'.tr, kind: K.number, required: true),
      F('width_in', 'Sawn: width, inches'.tr, kind: K.number),
      F('thickness_in', 'Sawn: thickness, inches'.tr, kind: K.number),
      F('girth_in', 'Log: girth, inches'.tr, kind: K.number),
      _choice(v, 'place_id', 'Depot'.tr, _named(places), required: true),
      F('bay', 'Stack or rack'.tr),
    ];

const _decimals = {
  'agreed_amount': 2, 'amount': 2, 'estimated_value': 2, 'sold_amount': 2, 'sold_tax': 2, //
  'quantity': 3, 'weight_kg': 3, 'length_ft': 2, 'width_in': 2, 'thickness_in': 2, 'girth_in': 2,
};

/// Turn a form's answers into what the server takes (in place), or say what is wrong.
/// [what] is "building", "dues", "payments", "costs", "recovered" or "depot". As on the
/// desktop, a zero left in a number means none.
String? tidy(String what, Map<String, Object?> d) {
  for (final e in _decimals.entries) {
    if (!d.containsKey(e.key)) continue;
    final n = numOf(d[e.key]);
    d[e.key] = n > 0 ? n.toStringAsFixed(e.value) : null;
  }
  switch (what) {
    case 'building':
      d['agreed_amount'] ??= '0';
    case 'costs':
      final trips = d['trips'];
      if (trips != null) {
        final n = int.tryParse('$trips');
        if (n == null || n < 1 || n > 1000) return 'Trips is a whole number.'.tr;
        d['trips'] = n;
      }
    case 'recovered':
      if (d['quantity'] == null) return 'Fill in: Quantity.'.tr;
      d['estimated_value'] ??= '0';
      if (d['state'] != 'sold') {
        for (final k in ['sold_on', 'sold_amount', 'sold_tax', 'buyer', 'sale_reference', 'sale_basis', 'weight_kg', 'weigh_slip']) {
          d[k] = null;
        }
      } else if (d['sold_on'] == null || d['sold_amount'] == null || d['sale_reference'] == null) {
        return 'A sale needs its date, amount and bill or receipt number.'.tr;
      } else if (d['sale_basis'] == 'weight' && d['weight_kg'] == null) {
        return 'Sold by weight: enter the kg from the weighbridge slip.'.tr;
      }
    case 'depot':
      final pieces = numOf(d['pieces']);
      if (pieces <= 0) return 'Fill in: Pieces.'.tr;
      if (pieces != pieces.truncate()) return 'Pieces is a whole number.'.tr;
      d['pieces'] = pieces.toInt();
      if (d['length_ft'] == null) return 'Fill in: Length of one, feet.'.tr;
      if (d['form'] == 'sawn') {
        if (d['width_in'] == null || d['thickness_in'] == null) return 'Sawn timber needs its width and thickness.'.tr;
        d['girth_in'] = null;
      } else {
        if (d['girth_in'] == null) return 'A log needs its girth.'.tr;
        d['width_in'] = d['thickness_in'] = null;
      }
  }
  return null;
}

Future<List<Map>> _active(ApiClient api, String path) async =>
    [for (final r in (await api.getJson(path) as List).cast<Map>()) if (r['is_active'] != false) r];

Widget _spaced(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 8), child: child);

// ---- the buildings ----------------------------------------------------------

/// Demolition contracts: one old building is one contract. The desktop's Demolition screen.
/// Coolies are marked on Daily labour with the building chosen there.
class DemolitionScreen extends StatefulWidget {
  const DemolitionScreen({super.key});
  @override
  State<DemolitionScreen> createState() => _DemolitionScreenState();
}

class _DemolitionScreenState extends State<DemolitionScreen> {
  int _gen = 0;

  Future<void> _add() async {
    final s = AppScope.of(context).session;
    final api = s.api;
    var places = <Map>[];
    if (!await guard(context, () async {
          places = [for (final p in await _active(api, '/plant-units/')) if (s.can(_write, p['id'])) p];
        }) ||
        !mounted) {
      return;
    }
    final v = await showForm(context, 'Add building'.tr, buildingFields(places), check: (v) => tidy('building', v));
    if (v == null || !mounted) return;
    if (await guard(context, () async => await api.postJson('/demolition/buildings', v), done: 'Saved'.tr) && mounted) {
      setState(() => _gen++);
    }
  }

  Future<void> _open(Map b) async {
    await pushScoped(context, BuildingScreen(id: '${b['id']}'));
    if (mounted) setState(() => _gen++); // it may have been changed or deleted there
  }

  /// Agreements waiting for the owner. None for others, or where the server has no agreements yet.
  Future<List> _waiting(ApiClient api) async {
    if (!AppScope.of(context).session.can(approveRight)) return const [];
    try {
      return await api.getJson('/demolition/agreements', {'status': 'pending'}) as List;
    } on ApiException {
      return const [];
    }
  }

  void _showWaiting(List waiting) => actionSheet(context, 'Waiting for approval'.tr, [
        for (final a in waiting)
          (
            '${a['number']}  ${a['building_name']} · ${a['party_name'] ?? ''}',
            () async {
              await pushScoped(context, AgreementApproval('${a['id']}'));
              if (mounted) setState(() => _gen++);
            },
          ),
      ]);

  List<Widget> _tools(BuildContext c, List waiting) {
    final s = AppScope.of(c).session;
    return [
      Wrap(spacing: 8, runSpacing: 4, children: [
        if (waiting.isNotEmpty)
          FilledButton(onPressed: () => _showWaiting(waiting), child: Text('Waiting for approval ({0})'.trf([waiting.length]))),
        if (s.can(signatureRight)) OutlinedButton(onPressed: () => pushScoped(c, const SignatureScreen()), child: Text('My signature'.tr)),
        OutlinedButton(
            onPressed: () => openPdf(c, '/demolition/buildings.pdf', 'demolition-buildings'), child: Text('Print all buildings'.tr)),
        if (s.can(_write))
          OutlinedButton(
              onPressed: () => openPdf(c, '/demolition/for-sale.pdf', 'demolition-unsold'), child: Text('Print unsold items'.tr)),
      ]),
      gap(),
    ];
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Demolition'.tr,
        fab: AppScope.of(context).session.can(_write) ? addFab('Add building'.tr, _add) : null,
        body: Loader<(List, List)>(
          key: ValueKey(_gen),
          load: (api) async => (await api.getJson('/demolition/buildings') as List, await _waiting(api)),
          builder: (c, got, reload) {
            final (rows, waiting) = got;
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            ..._tools(c, waiting),
            if (rows.isEmpty) hint('No buildings yet.'.tr),
            for (final b in rows.cast<Map>())
              _spaced(RowCard(
                title: '${b['code']}  ${b['name']}',
                lines: ['${word(clients, b['client_kind'])} · ${word(statuses, b['status'])}'],
                trailing: const Icon(Icons.chevron_right, color: textMuted),
                onTap: () => _open(b),
              )),
          ]);
          },
        ),
      );
}

// ---- one building -----------------------------------------------------------

List<String> get _tabs => ['Money'.tr, 'Costs'.tr, 'What came out'.tr, 'Pictures'.tr, 'Partners'.tr];

List<(String, Object?)> get _ways => <(String, Object?)>[('Partner gave us'.tr, 'in'), ('We gave the partner'.tr, 'out')];
List<(String, Object?)> get _ourWays => <(String, Object?)>[('We put in'.tr, 'in'), ('We took back'.tr, 'out')];
List<(String, Object?)> get _termKinds => <(String, Object?)>[
  ('Partner: fixed percentage'.tr, 'percent'), ('Partner: by money put in'.tr, 'invested'), ('Debt: we return it'.tr, 'debt'), //
];

String termWords(Map p) {
  if (p['kind'] == 'debt') return 'Debt'.tr;
  return '${qtyText(p['share_percent'])}%${p['kind'] == 'invested' ? ' by money'.tr : ''}';
}

String resultWords(Object? v) {
  final n = num.tryParse('$v') ?? 0;
  return '${n < 0 ? 'loss'.tr : 'profit'.tr} ${rupees(n.abs())}';
}

/// Above zero we owe the partner; below zero the partner owes us.
String standing(Object? balance) {
  final n = num.tryParse('$balance') ?? 0;
  if (n == 0) return 'Settled'.tr;
  return n > 0 ? 'We owe {0}'.trf([rupees(n)]) : 'Owes us {0}'.trf([rupees(-n)]);
}

/// One building: its statement, then money, costs, what came out and pictures.
class BuildingScreen extends StatefulWidget {
  const BuildingScreen({super.key, required this.id});
  final String id;
  @override
  State<BuildingScreen> createState() => _BuildingScreenState();
}

class _BuildingScreenState extends State<BuildingScreen> {
  int _tab = 0;
  bool _sending = false; // pictures on their way

  String get _base => '/demolition/buildings/${widget.id}';

  bool _may(String action, Map b) => AppScope.of(context).session.can(action, b['place_id']);

  Future<void> _save(Future<void> Function(ApiClient api) call, Future<void> Function() reload) async {
    final api = AppScope.of(context).session.api;
    if (await guard(context, () => call(api), done: 'Saved'.tr) && mounted) await reload();
  }

  /// [what] is "dues", "payments", "costs" or "recovered".
  Future<void> _add(String what, String title, List<F> fields, Future<void> Function() reload) async {
    final v = await showForm(context, title, fields, check: (v) => tidy(what, v));
    if (v != null && mounted) await _save((api) => api.postJson('$_base/$what', v), reload);
  }

  Future<void> _edit(Map b, Future<void> Function() reload) async {
    final s = AppScope.of(context).session;
    final api = s.api;
    var places = <Map>[];
    if (!await guard(context, () async {
          places = [for (final p in await _active(api, '/plant-units/')) if (s.can(_write, p['id'])) p];
        }) ||
        !mounted) {
      return;
    }
    final v = await showForm(context, 'Edit building'.tr, buildingFields(places, b), check: (v) => tidy('building', v));
    if (v != null && mounted) await _save((api) => api.putJson(_base, v), reload);
  }

  Future<void> _remove(Map b) async {
    if (!await confirm(context, 'Delete building'.tr,
            'Delete {0} {1}? Only one with nothing recorded on it can be deleted.'.trf([b['code'], b['name']]), ok: 'Delete'.tr) ||
        !mounted) {
      return;
    }
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => await api.deleteJson(_base), done: 'Deleted'.tr) && mounted) Navigator.pop(context);
  }

  /// [what] is "payments", "costs" or "partner-money". The line stays on record, marked undone.
  Future<void> _undo(String what, Map row, Future<void> Function() reload) async {
    final v = await showForm(context, 'Why undo {0}? (kept on record)'.trf([rupees(row['amount'])]), [F('reason', 'Why'.tr, required: true)],
        ok: 'Undo'.tr, check: (v) => '${v['reason']}'.length < 3 ? 'Say why, in a few words.'.tr : null);
    if (v != null && mounted) await _save((api) => api.postJson('/demolition/$what/${row['id']}/void', v), reload);
  }

  Future<void> _editFound(Map x, Future<void> Function() reload) async {
    final v = await showForm(context, 'What came out'.tr, _foundFields(x), check: (v) => tidy('recovered', v));
    if (v != null && mounted) await _save((api) => api.putJson('/demolition/recovered/${x['id']}', v), reload);
  }

  /// Receive recovered wood into the timber depot; it is a timber lot from then on.
  Future<void> _toDepot(Map b, Map x, Future<void> Function() reload) async {
    final s = AppScope.of(context).session;
    final api = s.api;
    var species = <Map>[], grades = <Map>[], places = <Map>[];
    if (!await guard(context, () async {
          species = await _active(api, '/timber/species');
          grades = await _active(api, '/timber/grades');
          places = [for (final p in await _active(api, '/plant-units/')) if (s.can(_write, p['id'])) p];
        }) ||
        !mounted) {
      return;
    }
    if (species.isEmpty) return snack(context, 'Add the kinds of wood in Timber depot first.'.tr);
    final here = b['place_id'];
    final v = await showForm(
        context,
        'To timber depot'.tr,
        _depotFields(species, grades, [...places.where((p) => p['id'] == here), ...places.where((p) => p['id'] != here)], {
          'form': x['kind'] == 'log' ? 'log' : 'sawn',
          'pieces': x['unit'] == 'pc' ? qtyText(x['quantity']) : 1,
        }),
        check: (v) => tidy('depot', v));
    if (v == null || !mounted) return;
    Map? lot;
    if (await guard(context, () async => lot = await api.postJson('/demolition/recovered/${x['id']}/to-timber', v) as Map) && mounted) {
      snack(context, 'Now in the depot as lot {0}, {1} cft'.trf([lot!['lot_code'], qtyText(lot!['cft'])]));
      await reload();
    }
  }

  Future<void> _addPictures(Future<void> Function() reload) async {
    final api = AppScope.of(context).session.api;
    final files = await ImagePicker().pickMultiImage();
    if (files.isEmpty || !mounted) return;
    final about = await showForm(context, '{0} picture(s)'.trf([files.length]), [
      F('stage', 'These pictures show'.tr, kind: K.choice, choices: stages, initial: 'during'),
      F('caption', 'What they show'.tr),
    ], ok: 'Add'.tr);
    if (about == null || !mounted) return;
    setState(() => _sending = true);
    final refused = await sendPictures(api, widget.id, files, about);
    if (!mounted) return;
    setState(() => _sending = false);
    if (refused.isEmpty) {
      snack(context, 'Pictures added'.tr);
    } else {
      await infoSheet(context, 'Pictures'.tr, [Text('Not added:\n{0}'.trf([refused.take(10).join('\n')]))]);
    }
    if (mounted) await reload();
  }

  /// A payment or cost line; once undone it says why, and cannot be undone again.
  Widget _moneyRow(String title, List<String> lines, Map x, bool may, VoidCallback undo) => _spaced(RowCard(
        title: title,
        lines: [...lines, if (x['voided_at'] != null) 'Undone: {0}'.trf([x['void_reason']])],
        trailing: x['voided_at'] == null && may ? TextButton(onPressed: undo, child: Text('Undo'.tr)) : null,
      ));

  List<Widget> _moneyTab(Map b, Map s, Future<void> Function() reload) {
    final may = _may(_money, b);
    final dues = (s['dues'] as List).cast<Map>(), payments = (s['payments'] as List).cast<Map>();
    return [
      if (may)
        Wrap(spacing: 10, runSpacing: 8, children: [
          FilledButton(onPressed: () => _add('payments', 'Payment'.tr, _paymentFields(), reload), child: Text('Add payment'.tr)),
          OutlinedButton(onPressed: () => _add('dues', 'Instalment'.tr, _dueFields(), reload), child: Text('Add instalment'.tr)),
        ]),
      heading('Instalments expected'.tr),
      if (dues.isEmpty) hint('None.'.tr),
      for (final x in dues)
        _spaced(RowCard(title: rupees(x['amount']), lines: ['Due on {0}'.trf([showDate(x['due_date'])]), '${x['note'] ?? ''}'])),
      heading('Payments'.tr),
      if (payments.isEmpty) hint('None.'.tr),
      for (final x in payments)
        _moneyRow(
            rupees(x['amount']),
            ['${showDate(x['paid_on'])} · ${word(_purposes, x['purpose'])} · ${word(_methods, x['method'])}', '${x['reference'] ?? ''}'],
            x,
            may,
            () => _undo('payments', x, reload)),
    ];
  }

  Future<void> _partnerForm(Map? p, Future<void> Function() reload) async {
    final v = await showForm(context, p == null ? 'Add partner or lender'.tr : 'Edit'.tr, [
      F('name', 'Name'.tr, initial: p?['name'], required: true),
      F('kind', 'Terms'.tr, kind: K.choice, initial: p?['kind'] ?? 'percent', choices: _termKinds, required: true),
      F('share_percent', 'Share, % of profit or loss'.tr,
          kind: K.number,
          initial: p?['kind'] == 'percent' ? p!['share_percent'] : null,
          required: true,
          when: (v) => v['kind'] == 'percent'),
    ]);
    if (v == null || !mounted) return;
    if (v['kind'] != 'percent') v['share_percent'] = null;
    await _save((api) => p == null ? api.postJson('$_base/partners', v) : api.putJson('/demolition/partners/${p['id']}', v), reload);
  }

  Future<void> _partnerMoney(Map p, Future<void> Function() reload) async {
    final v = await showForm(context, 'Money: {0}'.trf([p['name']]), [
      F('paid_on', 'Date'.tr, kind: K.date),
      F('direction', 'Which way'.tr, kind: K.choice, initial: 'in', choices: _ways, required: true),
      F('amount', 'Amount'.tr, kind: K.money, required: true),
      F('method', 'By'.tr, kind: K.choice, initial: 'cash', choices: _methods),
      F('note', 'Note'.tr),
    ]);
    if (v != null && mounted) await _save((api) => api.postJson('/demolition/partners/${p['id']}/money', v), reload);
  }

  Future<void> _ourMoney(Future<void> Function() reload) async {
    final v = await showForm(context, 'Our money in this building'.tr, [
      F('paid_on', 'Date'.tr, kind: K.date),
      F('direction', 'Which way'.tr, kind: K.choice, initial: 'in', choices: _ourWays, required: true),
      F('amount', 'Amount'.tr, kind: K.money, required: true),
      F('method', 'By'.tr, kind: K.choice, initial: 'cash', choices: _methods),
      F('note', 'Note'.tr),
    ]);
    if (v != null && mounted) await _save((api) => api.postJson('$_base/our-money', v), reload);
  }

  Future<void> _removePartner(Map p, Future<void> Function() reload) async {
    if (!await confirm(context, 'Partners'.tr, 'Remove {0}? Only a partner with no money recorded can be removed.'.trf([p['name']]),
            ok: 'Remove'.tr) ||
        !mounted) {
      return;
    }
    await _save((api) async => await api.deleteJson('/demolition/partners/${p['id']}'), reload);
  }

  List<Widget> _partnerTab(Map b, Map view, Future<void> Function() reload) {
    final may = _may(_money, b);
    final partners = (view['partners'] as List).cast<Map>(), money = (view['money'] as List).cast<Map>();
    final names = {for (final p in partners) p['id']: p['name']};
    return [
      hint(partners.isEmpty
          ? 'No partners: this building is all yours.'.tr
          : 'Building so far: {0}. Your part ({1}%): {2}.\n'
              'Counting what is unsold at its estimate: {3}, your part {4}.'.trf([resultWords(view['result']), qtyText(view['our_percent']), resultWords(view['our_share']), resultWords(view['result_with_yard']), resultWords(view['our_share_with_yard'])])),
      if (view['basis'] == 'invested')
        hint(view['our_money_missing'] == true
            ? 'Record your own money with "Our money": until then the split is wrong.'.tr
            : 'You put in {0}.'.trf([rupees(view['our_invested'])])),
      gap(),
      if (may)
        Wrap(spacing: 10, runSpacing: 8, children: [
          FilledButton(onPressed: () => _partnerForm(null, reload), child: Text('Add partner or lender'.tr)),
          if (view['basis'] == 'invested') OutlinedButton(onPressed: () => _ourMoney(reload), child: Text('Our money'.tr)),
        ]),
      for (final p in partners)
        _spaced(RowCard(
          title: '${p['name']}  ${termWords(p)}',
          lines: [
            'Put in {0} · Taken out {1}'.trf([rupees(p['put_in']), rupees(p['taken_out'])]),
            p['kind'] == 'debt' ? standing(p['balance']) : 'Share: {0} · {1}'.trf([resultWords(p['share']), standing(p['balance'])]),
          ],
          onTap: may
              ? () => actionSheet(context, '${p['name']}', [
                    ('Money'.tr, () => _partnerMoney(p, reload)),
                    ('Edit'.tr, () => _partnerForm(p, reload)),
                    ('Remove'.tr, () => _removePartner(p, reload)),
                  ])
              : null,
        )),
      heading('Money in and out'.tr),
      if (money.isEmpty) hint('None.'.tr),
      for (final x in money)
        _moneyRow(
            rupees(x['amount']),
            ['${showDate(x['paid_on'])} · ${names[x['partner_id']] ?? 'Us'.tr} · ${word(names.containsKey(x['partner_id']) ? _ways : _ourWays, x['direction'])}', '${x['note'] ?? ''}'],
            x,
            may,
            () => _undo('partner-money', x, reload)),
    ];
  }

  List<Widget> _costTab(Map b, Map s, Future<void> Function() reload) {
    final may = _may(_write, b);
    final costs = (s['costs'] as List).cast<Map>();
    return [
      if (may)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(onPressed: () => _add('costs', 'Cost'.tr, _costFields(), reload), child: Text('Add cost'.tr)),
        ),
      gap(),
      if (costs.isEmpty) hint('No costs yet.'.tr),
      for (final x in costs)
        _moneyRow(
            '${word(_costKinds, x['kind'])}  ·  ${rupees(x['amount'])}',
            [
              [showDate(x['spent_on']), x['payee']].where((v) => v != null).join(' · '),
              [x['vehicle_no'], if (x['trips'] != null) '{0} trip(s)'.trf([x['trips']]), x['note']].where((v) => v != null).join(' · '),
            ],
            x,
            may,
            () => _undo('costs', x, reload)),
    ];
  }

  List<Widget> _foundTab(Map b, Map s, Future<void> Function() reload) {
    final may = _may(_write, b);
    final found = (s['recovered'] as List).cast<Map>();
    return [
      if (may)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
              onPressed: () => _add('recovered', 'What came out'.tr, _foundFields(), reload), child: Text('Add what came out'.tr)),
        ),
      gap(),
      if (found.isEmpty) hint('Nothing listed yet.'.tr),
      for (final x in found) _foundRow(b, x, may, reload),
    ];
  }

  Widget _foundRow(Map b, Map x, bool may, Future<void> Function() reload) {
    final open = may && x['state'] != 'in_depot'; // in the depot it is a timber lot: changed and sold there
    final toDepot = _unsold.contains(x['state']) && (_wooden.contains(x['kind']) || x['wood'] != null);
    final sold = soldText(x);
    return _spaced(RowCard(
      title: _foundName(x),
      lines: [
        '${x['description'] ?? ''}',
        '{0} {1} · worth about {2} · {3}'.trf([qtyText(x['quantity']), x['unit'], rupees(x['estimated_value']), word(_shownStates, x['state'])]),
        if (sold.isNotEmpty) 'Sold for {0}'.trf([sold]),
      ],
      trailing: open ? const Icon(Icons.more_vert, color: textMuted) : null,
      onTap: !open
          ? null
          : () => actionSheet(context, _foundName(x), [
                ('Edit / sell'.tr, () => _editFound(x, reload)),
                if (toDepot) ('To timber depot'.tr, () => _toDepot(b, x, reload)),
              ]),
    ));
  }

  List<Widget> _head(Map s, Future<void> Function() reload) {
    final b = s['building'] as Map;
    final who = [b['client_name'], b['address'], b['order_no']].where((v) => v != null && v != '').join(' · ');
    return [
      Text('${b['code']}  ${b['name']}', style: serif(24)),
      if (who.isNotEmpty) hint(who),
      gap(),
      Wrap(spacing: 10, runSpacing: 8, children: [
        OutlinedButton(
            onPressed: () => openPdf(context, '$_base/statement.pdf', '${b['code']}-statement'), child: Text('Print statement'.tr)),
        OutlinedButton(onPressed: () => pushScoped(context, AgreementScreen(b)), child: Text('Agreement'.tr)),
        if (b['latitude'] != null)
          OutlinedButton(onPressed: () => openMap(context, b['latitude'], b['longitude']), child: Text('Open on map'.tr)),
        if (_may(_write, b)) OutlinedButton(onPressed: () => _edit(b, reload), child: Text('Edit'.tr)),
        if (_may(_delete, b)) OutlinedButton(onPressed: () => _remove(b), child: Text('Delete'.tr)),
      ]),
      gap(),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: SelectableText([
            if (b['about'] != null) '${b['about']}\n',
            summary(s),
            if (b['tax_note'] != null) 'Tax: {0}'.trf([b['tax_note']]),
          ].join('\n')),
        ),
      ),
      gap(),
      Wrap(spacing: 8, children: [
        for (var i = 0; i < _tabs.length; i++)
          ChoiceChip(label: Text(_tabs[i]), selected: _tab == i, onSelected: (_) => setState(() => _tab = i)),
      ]),
      gap(),
    ];
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Demolition'.tr,
        body: Loader<Map>(
          load: (api) async => {
            ...await api.getJson('$_base/statement') as Map,
            'partnership': await api.getJson('$_base/partners'),
          },
          builder: (c, s, reload) {
            final b = s['building'] as Map;
            return CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                sliver: SliverList.list(children: [
                  ..._head(s, reload),
                  if (_tab == 0) ..._moneyTab(b, s, reload),
                  if (_tab == 1) ..._costTab(b, s, reload),
                  if (_tab == 2) ..._foundTab(b, s, reload),
                  if (_tab == 4) ..._partnerTab(b, s['partnership'] as Map, reload),
                ]),
              ),
              if (_tab == 3)
                ...pictureSlivers(c, (s['photos'] as List? ?? const []).cast<Map>(),
                    mayWrite: _may(_write, b), sending: _sending, add: () => _addPictures(reload), changed: reload),
            ]);
          },
        ),
      );
}

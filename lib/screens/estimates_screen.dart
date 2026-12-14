import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../whatsapp.dart';
import '../lang.dart';

// Estimates (backend /estimates): work out a price for an enquiry from its costs, hand the
// customer a quotation, and turn a yes into an order or a demolition job. The server does the
// adding up. As the desktop's ui/estimates_screen.py.

const _write = 'sales:estimate:write';

List<(String, Object?)> get estimateKinds => <(String, Object?)>[
  ('Furniture'.tr, 'furniture'),
  ('Carving'.tr, 'carving'),
  ('Timber'.tr, 'timber'),
  ('Demolition'.tr, 'demolition'),
];
List<(String, Object?)> get _sections => <(String, Object?)>[
  ('Wood'.tr, 'wood'),
  ('Labour'.tr, 'labour'),
  ('Carving'.tr, 'carving'),
  ('Hardware'.tr, 'hardware'),
  ('Finish'.tr, 'finish'),
  ('Transport'.tr, 'transport'),
  ('Machine'.tr, 'machine'),
  ('Permit'.tr, 'permit'),
  ('Other'.tr, 'other'),
];

/// The kinds of cost a line can be; demolition also lists what the recovered material will fetch.
List<(String, Object?)> sectionsFor(Object? kind) =>
    [..._sections, if (kind == 'demolition') ('Recovered material'.tr, 'recovered')];

String estimateTotal(Map e) => e['direction'] == 'we_pay' ? 'We pay {0}'.trf([rupees(e['total'])]) : rupees(e['total']);

String timberName(Map p) =>
    [p['species'], p['form'], p['grade']].where((x) => x != null && '$x'.isNotEmpty).join(', ');

/// A wood line filled from one row of the timber price list.
Map<String, Object?> priceLine(Map p, Object? quantity) => {
      'section': 'wood',
      'description': timberName(p),
      'quantity': quantity,
      'unit': p['unit'],
      'rate': p['rate'],
      'species_id': p['species_id'],
      'grade_id': p['grade_id'],
      'form': p['form'],
    };

/// What is wrong with the estimate, or null.
String? estimateProblem(Map e) {
  if ('${e['title'] ?? ''}'.trim().length < 3) return 'Say what is being priced.'.tr;
  if ('${e['party_name'] ?? ''}'.trim().isEmpty) return 'Say who the estimate is for.'.tr;
  if ((e['lines'] as List? ?? const []).isEmpty) return 'Add at least one line.'.tr;
  return null;
}

/// What is sent to save it. What this screen does not show (piece, species) goes back untouched.
Map<String, Object?> estimateBody(Map e) {
  final quoted = numOf(e['quoted_amount']);
  return {
    for (final key in ['kind', 'title', 'customer_id', 'building_id', 'direction', 'party_name', 'party_phone', 'party_address', 'notes'])
      key: e[key],
    'lines': [
      for (final l in (e['lines'] as List).cast<Map>())
        {
          for (final key in ['piece', 'species_id', 'grade_id', 'form'])
            if (l[key] != null) key: l[key],
          'section': l['section'],
          'description': l['description'],
          'quantity': numOf(l['quantity']).toStringAsFixed(3),
          'unit': l['unit'] ?? 'pc',
          'rate': numOf(l['rate']).toStringAsFixed(2),
        },
    ],
    'profit_percent': numOf(e['profit_percent']).toStringAsFixed(2),
    'gst_percent': numOf(e['gst_percent']).toStringAsFixed(2),
    'quoted_amount': quoted > 0 ? quoted.toStringAsFixed(2) : null,
    // left out: the server fills in the shop's usual number of days
    if (numOf(e['valid_days']) > 0) 'valid_days': numOf(e['valid_days']).round(),
  };
}

class EstimatesScreen extends StatefulWidget {
  const EstimatesScreen({super.key});

  @override
  State<EstimatesScreen> createState() => _EstimatesScreenState();
}

class _EstimatesScreenState extends State<EstimatesScreen> {
  int _round = 0;

  Future<void> _open(Map? estimate) async {
    await pushScoped(context, EstimatePage(estimate));
    if (mounted) setState(() => _round++);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Estimates'.tr,
        subtitle: 'Price an enquiry'.tr,
        fab: AppScope.of(context).session.can(_write) ? addFab('New estimate'.tr, () => _open(null)) : null,
        body: Loader<List>(
          key: ValueKey(_round),
          load: (api) async => await api.getJson('/estimates', {'limit': '100'}) as List,
          builder: (c, rows, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
            if (rows.isEmpty) Text('No estimates yet.'.tr, style: TextStyle(color: textMuted)),
            for (final e in rows.cast<Map>())
              RowCard(
                title: '${e['title']}',
                lines: ['${e['party_name']} · ${e['number']}', '${e['status']}'],
                trailing: Text(estimateTotal(e), style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => _open(e),
              ),
          ]),
        ),
      );
}

/// One estimate: who it is for, its cost lines, and what can be done with it.
class EstimatePage extends StatefulWidget {
  const EstimatePage(this.estimate, {super.key});
  final Map? estimate;

  @override
  State<EstimatePage> createState() => _EstimatePageState();
}

class _EstimatePageState extends State<EstimatePage> {
  late Map<String, Object?> _e = widget.estimate == null
      ? {'kind': 'furniture', 'lines': <Map>[], 'status': 'open'}
      : Map<String, Object?>.from(widget.estimate!);
  late bool _unsaved = widget.estimate == null;
  bool _busy = false;

  List<Map> get _lines => (_e['lines'] as List).cast<Map>();

  void _change(Map<String, Object?> changes) => setState(() {
        _e = {..._e, ...changes};
        _unsaved = true;
      });

  Future<void> _details() async {
    final v = await showForm(context, 'Details'.tr, [
      F('kind', 'Kind'.tr, kind: K.choice, choices: estimateKinds, initial: _e['kind']),
      F('title', 'For'.tr, initial: _e['title'], required: true, hint: 'e.g. Teak dining table'.tr),
      F('party_name', 'Customer'.tr, initial: _e['party_name'], required: true),
      F('party_phone', 'Phone'.tr, initial: _e['party_phone']),
      F('party_address', 'Address'.tr, initial: _e['party_address']),
      F('profit_percent', 'Profit %'.tr, kind: K.number, initial: _e['profit_percent']),
      F('gst_percent', 'GST %'.tr, kind: K.number, initial: _e['gst_percent']),
      F('quoted_amount', 'My own price, before GST'.tr, kind: K.money, initial: _e['quoted_amount'], hint: 'Empty: work it out'.tr),
      F('valid_days', 'Quotation valid for (days)'.tr, kind: K.number, initial: _e['valid_days'], hint: 'Empty: the usual'.tr),
      F('notes', 'Note on the quotation'.tr, initial: _e['notes']),
    ], ok: 'OK'.tr);
    if (v != null) _change(v);
  }

  /// Add a line, or edit the one at [index]. A quantity of 0 removes it.
  Future<void> _line([int? index]) async {
    final old = index == null ? const {} : _lines[index];
    final v = await showForm(context, index == null ? 'Add a cost'.tr : 'Edit the line'.tr, [
      F('section', 'Kind of cost'.tr, kind: K.choice, choices: sectionsFor(_e['kind']), initial: old['section'] ?? 'wood'),
      F('description', 'Description'.tr, initial: old['description'], required: true),
      F('quantity', index == null ? 'Quantity'.tr : 'Quantity (0 removes the line)'.tr, kind: K.number, initial: old['quantity'] ?? 1),
      F('unit', 'Unit'.tr, initial: old['unit'] ?? 'pc'),
      F('rate', 'Rate'.tr, kind: K.money, initial: old['rate']),
    ], ok: 'OK'.tr);
    if (v == null) return;
    final lines = [..._lines];
    final line = {...old, ...v};
    if (index == null) {
      if (numOf(v['quantity']) > 0) lines.add(line);
    } else if (numOf(v['quantity']) > 0) {
      lines[index] = line;
    } else {
      lines.removeAt(index);
    }
    _change({'lines': lines});
  }

  Future<void> _fromPriceList() async {
    final List prices;
    try {
      prices = await AppScope.of(context).session.api.getJson('/timber/prices') as List;
    } on ApiException catch (e) {
      if (mounted) snack(context, e.message);
      return;
    }
    if (!mounted) return;
    if (prices.isEmpty) return snack(context, 'No rates in the timber price list yet.'.tr);
    final v = await showForm(context, 'Timber from the price list'.tr, [
      F('price', 'Timber'.tr, kind: K.choice, required: true, choices: [
        for (var i = 0; i < prices.length; i++)
          ('{0} · {1} per {2}'.trf([timberName(prices[i] as Map), rupees(prices[i]['rate']), prices[i]['unit']]), i),
      ]),
      F('quantity', 'Quantity'.tr, kind: K.number, initial: 1),
    ], ok: 'Add'.tr);
    if (v == null || numOf(v['quantity']) <= 0) return;
    _change({'lines': [..._lines, priceLine(prices[v['price'] as int] as Map, v['quantity'])]});
  }

  Future<void> _run(Future<Object?> Function(ApiClient api) call, {String done = 'Saved'}) async {
    setState(() => _busy = true);
    final api = AppScope.of(context).session.api;
    await guard(context, () async {
      final saved = await call(api) as Map;
      if (mounted) {
        setState(() {
          _e = Map<String, Object?>.from(saved);
          _unsaved = false;
        });
      }
    }, done: done.tr);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    final problem = estimateProblem(_e);
    if (problem != null) return snack(context, problem);
    final body = estimateBody(_e);
    await _run((api) => _e['id'] == null ? api.postJson('/estimates', body) : api.putJson('/estimates/${_e['id']}', body));
  }

  Future<void> _quotation() async {
    await _run((api) => api.postJson('/estimates/${_e['id']}/quotation', {}), done: 'Quotation ready'.tr);
    if (mounted && _e['letter_id'] != null) await openPdf(context, '/letters/${_e['letter_id']}/pdf', '${_e['number']}');
  }

  Future<void> _accept() async {
    final kind = _e['kind'];
    final body = <String, Object?>{};
    if (kind == 'demolition' && _e['building_id'] == null) {
      final List places;
      try {
        places = await AppScope.of(context).session.api.getJson('/plant-units/') as List;
      } on ApiException catch (e) {
        if (mounted) snack(context, e.message);
        return;
      }
      if (!mounted) return;
      final v = await showForm(context, 'Customer said yes'.tr, [
        F('place_id', 'Managed from'.tr, kind: K.choice, choices: [for (final p in places) ('${p['name']}', p['id'])], required: true),
        F('client_kind', 'Client'.tr, kind: K.choice, choices: [('Private'.tr, 'private'), ('Government'.tr, 'government')], initial: 'private'),
      ], ok: 'Accept'.tr, about: 'This adds the building under Demolition as won.'.tr);
      if (v == null) return;
      body.addAll(v);
    } else if (kind == 'furniture' || kind == 'carving') {
      final v = await showForm(context, 'Customer said yes'.tr, [
        F('expected_delivery', 'Deliver by'.tr, kind: K.date, initial: isoDate(DateTime.now().add(const Duration(days: 30)))),
      ], ok: 'Accept'.tr, about: 'This makes a new order under Orders.'.tr);
      if (v == null) return;
      body.addAll(v);
    } else if (!await confirm(context, 'Customer said yes'.tr, 'Mark it accepted? Bill timber under New Bill.'.tr, ok: 'Accept'.tr)) {
      return;
    }
    if (!mounted) return;
    await _run((api) => api.postJson('/estimates/${_e['id']}/accept', body), done: 'Accepted'.tr);
  }

  Future<void> _reject() async {
    if (!await confirm(context, 'Reject'.tr, 'Close {0} as rejected?'.trf([_e['number']])) || !mounted) return;
    await _run((api) => api.postJson('/estimates/${_e['id']}/reject', {}), done: 'Closed'.tr);
  }

  @override
  Widget build(BuildContext context) {
    final mayEdit = AppScope.of(context).session.can(_write) && _e['status'] == 'open';
    final saved = _e['id'] != null && !_unsaved;
    return Screen(
      title: '${_e['number'] ?? 'New estimate'.tr}',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('${_e['title'] ?? 'What is being priced?'.tr}', style: serif(24)),
        if (_e['party_name'] != null) hint('${_e['party_name']} ${_e['party_phone'] ?? ''}'),
        if (mayEdit) ...[gap(), OutlinedButton(onPressed: _details, child: Text('Customer, profit and GST'.tr))],
        heading('Costs'.tr),
        if (_lines.isEmpty) hint('Nothing added yet.'.tr),
        for (var i = 0; i < _lines.length; i++)
          RowCard(
            title: '${_lines[i]['description']}',
            lines: ['${numOf(_lines[i]['quantity'])} ${_lines[i]['unit'] ?? 'pc'} × ${rupees(_lines[i]['rate'])}'],
            trailing: Text(rupees(numOf(_lines[i]['quantity']) * numOf(_lines[i]['rate']))),
            onTap: mayEdit ? () => _line(i) : null,
          ),
        if (mayEdit) ...[
          OutlinedButton(onPressed: () => _line(), child: Text('Add a cost'.tr)),
          gap(),
          OutlinedButton(onPressed: _fromPriceList, child: Text('Add timber from the price list'.tr)),
        ],
        if (saved) ...[
          gap(14),
          kv('Our cost'.tr, rupees(_e['cost'])),
          kv('Price before GST'.tr, rupees(_e['price'])),
          kv('GST'.tr, rupees(_e['gst_amount'])),
          kv(_e['direction'] == 'we_pay' ? 'We pay'.tr : 'Customer pays'.tr, rupees(_e['total'])),
          kv('Our profit'.tr, rupees(_e['expected_profit'])),
        ],
        if (mayEdit) ...[
          gap(14),
          if (_unsaved)
            FilledButton(onPressed: _busy ? null : _save, child: Text('Save and work out the price'.tr))
          else ...[
            FilledButton(onPressed: _busy ? null : _quotation, child: Text('Quotation'.tr)),
            gap(),
            OutlinedButton(
                onPressed: () => openWhatsApp(context, _e['party_phone'] as String?, estimateMessage(_e)),
                child: Text('Send on WhatsApp'.tr)),
            gap(),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: _busy ? null : _accept, child: Text('Accept'.tr))),
              const SizedBox(width: 12),
              Expanded(child: OutlinedButton(onPressed: _busy ? null : _reject, child: Text('Reject'.tr))),
            ]),
          ],
        ],
      ]),
    );
  }
}

import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';

// Accounts: the finance ledger, as the desktop's ui/finance_screen.py and journal_dialog.py.
// Records post to the books by themselves. Only the owner changes them by hand: a new entry
// (opening balances, money put in or taken out), and Correct or Reverse on one that was typed in.

const _write = 'finance:ledger:write';
const _balanceRight = 'finance:balance_sheet:read';
const _page = 50; // entries fetched at a time

const _periodChoices = [
  ('This month', 'month'),
  ('Last month', 'last'),
  ('This financial year', 'year'),
  ('All time', 'all'),
  ('Pick dates', 'custom'),
];
const _kinds = [('All', ''), ('Typed in', 'manual'), ('Posted by the app', 'posting'), ('Reversals', 'reversal')];
const _kindWords = {'manual': 'Typed in', 'posting': 'Posted by the app', 'reversal': 'Reversal'};
const _sourceWords = {
  'sale': 'Sale',
  'order_payment': 'Order payment',
  'purchase': 'Purchase',
  'expense': 'Expense',
  'wage': 'Wages',
  'advance': 'Staff advance',
  'machine': 'Machine',
};

/// (from, to) for a preset; (null, null) is all time. The financial year runs April to March.
(String?, String?) accountsRange(String key, [DateTime? now]) {
  final today = now ?? DateTime.now();
  if (key == 'year') return (isoDate(DateTime(today.month >= 4 ? today.year : today.year - 1, 4, 1)), isoDate(today));
  return periodRange(key == 'last' ? 'last_month' : key, today);
}

String sourceWords(Map entry) {
  final s = entry['source_type'] as String?;
  if (s == null || s.isEmpty) return _kindWords[entry['kind']] ?? '';
  final words = s.replaceAll('_', ' ');
  return _sourceWords[s] ?? '${words[0].toUpperCase()}${words.substring(1)}';
}

/// The line above the books: whether they agree with the profit report, and how far they are closed.
(String, bool) ledgerStatus(Map? recon, Map? closing) {
  final parts = <String>[];
  var ok = true;
  if (recon != null) {
    if (recon['agrees'] == true) {
      parts.add('The ledger agrees with the profit report.');
    } else {
      ok = false;
      final waiting = numOf(recon['to_post']).round(), changed = numOf(recon['to_reverse']).round();
      final bits = [
        if (waiting > 0) '$waiting record${waiting == 1 ? '' : 's'} not in the ledger yet',
        if (changed > 0) '$changed changed since posting',
      ];
      parts.add('The ledger and the profit report differ${bits.isEmpty ? '' : ' (${bits.join(', ')})'}. The owner can post the records.');
    }
  }
  if (closing?['closed_through'] != null) parts.add('Books are closed through ${showDate(closing!['closed_through'])}.');
  return (parts.join('  '), ok);
}

// ---- a typed-in entry -----------------------------------------------------

/// A line counts once it has an account or an amount.
bool _used(Map l) => l['account'] != null || numOf(l['debit']) != 0 || numOf(l['credit']) != 0;

/// (debits, credits) in paise, so that two sides that look equal are equal.
(int, int) journalPaise(List<Map> lines) {
  int sum(String key) => lines.where(_used).fold(0, (a, l) => a + (numOf(l[key]) * 100).round());
  return (sum('debit'), sum('credit'));
}

String journalSums(List<Map> lines) {
  final (d, c) = journalPaise(lines);
  final both = 'Debits ${rupees(d / 100)}  ·  Credits ${rupees(c / 100)}';
  if (d == c) return d > 0 ? '$both  ·  Balanced' : 'Enter the amounts.';
  return '$both  ·  ${rupees((d - c).abs() / 100)} ${d > c ? 'more debit' : 'more credit'} than the other side';
}

String? journalProblem(String memo, List<Map> lines, {bool editing = false, String why = ''}) {
  if (memo.trim().length < 3) return 'Say what this entry is, in a few words.';
  final used = lines.where(_used).toList();
  if (used.length < 2) return 'An entry needs at least two lines.';
  for (final l in used) {
    if (l['account'] == null) return 'Choose an account on every line.';
    final debit = numOf(l['debit']), credit = numOf(l['credit']);
    if (debit < 0 || credit < 0) return 'Amounts cannot be negative.';
    if ((debit > 0) == (credit > 0)) return 'Each line is either a debit or a credit: fill in one of them.';
  }
  final (d, c) = journalPaise(lines);
  if (d != c) return 'Debits and credits must be equal.';
  if (editing && why.trim().length < 3) return 'Say why it is being corrected.';
  return null;
}

/// [why] is sent only when correcting: the server reverses the old entry and posts this one.
Map<String, Object?> journalBody(String date, String memo, List<Map> lines, [String? why]) {
  String? amount(Object? v) => numOf(v) > 0 ? numOf(v).toStringAsFixed(2) : null;
  return {
    'entry_date': date,
    'memo': memo.trim(),
    'lines': [
      for (final l in lines.where(_used))
        {
          'account': l['account'],
          'debit': amount(l['debit']),
          'credit': amount(l['credit']),
          'note': '${l['note'] ?? ''}'.trim().isEmpty ? null : '${l['note']}'.trim(),
        },
    ],
    'reason': ?why?.trim(),
  };
}

class _Line {
  _Line([Map? l])
      : account = l?['account'] as String?,
        debit = TextEditingController(text: numOf(l?['debit']) > 0 ? '${l!['debit']}' : ''),
        credit = TextEditingController(text: numOf(l?['credit']) > 0 ? '${l!['credit']}' : ''),
        note = TextEditingController(text: '${l?['note'] ?? ''}');

  final key = UniqueKey();
  String? account;
  final TextEditingController debit, credit, note;

  Map<String, Object?> get values =>
      {'account': account, 'debit': debit.text.trim(), 'credit': credit.text.trim(), 'note': note.text};

  void dispose() {
    debit.dispose();
    credit.dispose();
    note.dispose();
  }
}

/// A new entry, or the correction of [entry]. Pops true once the books have it.
class JournalEntryPage extends StatefulWidget {
  const JournalEntryPage(this.accounts, {super.key, this.entry});
  final List<Map> accounts;
  final Map? entry;

  @override
  State<JournalEntryPage> createState() => _JournalEntryPageState();
}

class _JournalEntryPageState extends State<JournalEntryPage> {
  late String _date = '${widget.entry?['entry_date'] ?? isoDate(DateTime.now())}';
  late final _memo = TextEditingController(text: '${widget.entry?['memo'] ?? ''}');
  final _why = TextEditingController();
  late final List<_Line> _lines = widget.entry == null
      ? [_Line(), _Line()]
      : [for (final l in widget.entry!['lines'] as List) _Line(l as Map)];
  late final List<Map> _accounts = widget.accounts.where((a) => a['is_active'] != false).toList()
    ..sort((a, b) => '${a['code']}'.compareTo('${b['code']}'));
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _memo.dispose();
    _why.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final lines = [for (final l in _lines) l.values];
    final editing = widget.entry != null;
    final problem = journalProblem(_memo.text, lines, editing: editing, why: _why.text);
    if (problem != null) return setState(() => _problem = problem);
    setState(() {
      _busy = true;
      _problem = null;
    });
    final api = AppScope.of(context).session.api;
    final body = journalBody(_date, _memo.text, lines, editing ? _why.text : null);
    try {
      if (editing) {
        await api.putJson('/finance/entries/${widget.entry!['id']}', body);
      } else {
        await api.postJson('/finance/journal', body);
      }
      if (!mounted) return;
      snack(context, 'Saved. The books are updated.');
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

  Widget _amount(TextEditingController c, String label) => Expanded(
        child: TextField(
          controller: c,
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, prefixText: '₹ '),
        ),
      );

  Widget _lineCard(_Line l) => Card(
        key: l.key,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _accounts.any((a) => a['code'] == l.account) ? l.account : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Account'),
                  items: [
                    for (final a in _accounts)
                      DropdownMenuItem(
                          value: '${a['code']}', child: Text('${a['code']}  ${a['name']}', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => l.account = v,
                ),
              ),
              if (_lines.length > 2)
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Remove this line',
                  onPressed: () => setState(() => _lines.remove(l)),
                ),
            ]),
            gap(),
            Row(children: [_amount(l.debit, 'Debit (money in)'), const SizedBox(width: 10), _amount(l.credit, 'Credit (money out)')]),
            gap(),
            TextField(controller: l.note, decoration: const InputDecoration(labelText: 'Note (optional)')),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final lines = [for (final l in _lines) l.values];
    final (d, c) = journalPaise(lines);
    return Screen(
      title: widget.entry == null ? 'New journal entry' : 'Correct the entry',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today, size: 16),
          label: Text(showDate(_date)),
          onPressed: () async {
            final now = DateTime.now();
            final p = await showDatePicker(
                context: context, initialDate: DateTime.tryParse(_date) ?? now, firstDate: DateTime(2000), lastDate: now);
            if (p != null && mounted) setState(() => _date = isoDate(p));
          },
        ),
        gap(),
        TextField(
          controller: _memo,
          decoration: const InputDecoration(labelText: 'What happened', hintText: 'e.g. Opening balances on 1 April'),
        ),
        gap(),
        for (final l in _lines) _lineCard(l),
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Add a line'),
          onPressed: () => setState(() => _lines.add(_Line())),
        ),
        Text(journalSums(lines), style: TextStyle(fontWeight: FontWeight.w600, color: d == c && d > 0 ? okGreen : brandBrown)),
        if (widget.entry != null) ...[
          gap(),
          TextField(controller: _why, decoration: const InputDecoration(labelText: 'Why is it being corrected? (kept on record)')),
        ],
        if (_problem != null) ...[gap(), Text(_problem!, style: const TextStyle(color: badRed))],
        gap(14),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
      ]),
    );
  }
}

// ---- the screen -----------------------------------------------------------

class _Books {
  _Books(this.recon, this.closing, this.data, this.accounts);
  final Map? recon, closing;
  final Object? data;
  final List<Map> accounts;
}

/// A read this person may not have is left out, not an error for the whole screen.
Future<Map?> _unlessForbidden(Future<dynamic> read) async {
  try {
    return await read as Map?;
  } on ApiException catch (e) {
    if (e.status == 403) return null;
    rethrow;
  }
}

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  String _view = 'pnl';
  String _period = 'month';
  (String?, String?) _range = accountsRange('month');
  String _kind = '';
  String _search = '';
  int _pages = 1;
  int _round = 0;

  void _reload() {
    if (mounted) setState(() => _round++);
  }

  Map<String, String> get _fromTo => {'from': ?_range.$1, 'to': ?_range.$2};
  Map<String, String> get _asOf => {'as_of': ?_range.$2};

  Future<_Books> _load(ApiClient api) async {
    var accounts = <Map>[];
    Object? data;
    switch (_view) {
      case 'pnl':
        data = await api.getJson('/finance/profit-and-loss', _fromTo);
      case 'balance':
        data = await api.getJson('/finance/balance-sheet', _asOf);
      case 'trial':
        data = await api.getJson('/finance/trial-balance', _asOf);
      case 'entries':
        final entries = <Map>[];
        for (var i = 0; i < _pages; i++) {
          final page = await api.getJson('/finance/entries',
              {..._fromTo, if (_kind.isNotEmpty) 'kind': _kind, 'limit': '$_page', 'offset': '${i * _page}'}) as List;
          entries.addAll(page.cast<Map>());
          if (page.length < _page) break;
        }
        data = entries;
        accounts = (await api.getJson('/finance/accounts') as List).cast<Map>();
      default:
        final trial = await api.getJson('/finance/trial-balance', _asOf) as Map;
        data = {for (final r in trial['rows'] as List) r['code']: r['balance']};
        accounts = (await api.getJson('/finance/accounts') as List).cast<Map>();
    }
    return _Books(
      await _unlessForbidden(api.getJson('/finance/reconciliation', _fromTo)),
      await _unlessForbidden(api.getJson('/finance/closing')),
      data,
      accounts,
    );
  }

  Future<void> _periodChosen(String key) async {
    var range = accountsRange(key);
    if (key == 'custom') {
      final v = await showForm(context, 'Pick dates', [
        F('from', 'From', kind: K.date, initial: _range.$1),
        F('to', 'To', kind: K.date, initial: _range.$2),
      ], ok: 'Show', check: (v) => '${v['from']}'.compareTo('${v['to']}') > 0 ? 'From is after To.' : null);
      if (v == null || !mounted) return;
      range = ('${v['from']}', '${v['to']}');
    }
    setState(() {
      _period = key;
      _range = range;
      _pages = 1;
    });
  }

  List<Widget> _report(String title, List rows, [Object? total]) => [
        heading(title),
        if (rows.isEmpty) hint('Nothing in this period.'),
        for (final r in rows) kv('${r['name']}', rupees(r['amount'])),
        if (total != null) kv('Total', rupees(total), color: brandBrown),
      ];

  List<Widget> _profitAndLoss(Map p) {
    final income = numOf(p['total_income']), expenses = numOf(p['total_expenses']), net = numOf(p['net_profit']);
    return [
      metricGrid([
        Metric('Income', rupees(income)),
        Metric('Expenses', rupees(expenses)),
        Metric(net < 0 ? 'Loss' : 'Net profit', rupees(net), color: net < 0 ? badRed : okGreen),
      ]),
      gap(),
      hint(income > 0
          ? 'Expenses are ${(expenses / income * 100).round()}% of income'
          : (expenses == 0 ? 'No income in this period' : 'Expenses and no income in this period')),
      ..._report('Income', p['income'] as List? ?? const []),
      ..._report('Expenses', p['expenses'] as List? ?? const []),
    ];
  }

  List<Widget> _balanceSheet(Map b) => [
        Text(
          'As of ${showDate(b['as_of'])}. ${b['balanced'] == true ? 'Assets equal liabilities plus worth.' : 'The sheet does not balance: assets differ from liabilities plus worth.'}',
          style: TextStyle(color: b['balanced'] == true ? okGreen : badRed, fontWeight: FontWeight.w600),
        ),
        ..._report('What the business has', b['assets'] as List? ?? const [], b['total_assets']),
        ..._report('What it owes', b['liabilities'] as List? ?? const [], b['total_liabilities']),
        ..._report(
            'What it is worth',
            [
              ...b['equity'] as List? ?? const [],
              {'name': 'Profit so far (not yet in equity)', 'amount': b['profit_so_far']},
            ],
            b['total_equity']),
      ];

  List<Widget> _trialBalance(Map t) => [
        Text(
          'As of ${showDate(t['as_of'])}: debits ${rupees(t['debit_balance_total'])} · credits ${rupees(t['credit_balance_total'])} · ${t['balanced'] == true ? 'balanced' : 'NOT balanced'}',
          style: TextStyle(color: t['balanced'] == true ? okGreen : badRed, fontWeight: FontWeight.w600),
        ),
        gap(),
        for (final r in t['rows'] as List? ?? const [])
          RowCard(
            title: '${r['name']}',
            lines: ['${r['code']} · ${r['type']}'],
            trailing: Text(numOf(r['debit_balance']) != 0 ? 'Dr ${rupees(r['debit_balance'])}' : 'Cr ${rupees(r['credit_balance'])}'),
          ),
      ];

  Future<void> _writeEntry(List<Map> accounts, [Map? entry]) async {
    if (await pushScoped<bool>(context, JournalEntryPage(accounts, entry: entry)) == true) _reload();
  }

  Future<void> _reverse(Map entry) async {
    final why = await askWhy(context, 'Reverse entry', 'Why is it being reversed?');
    if (why == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    await guard(context, () => api.postJson('/finance/entries/${entry['id']}/reverse', {'reason': why}),
        done: 'Saved. The books are updated.');
    _reload();
  }

  Future<void> _openEntry(Map e, List<Map> accounts) {
    // only an entry typed in by hand can be changed here; the others are fixed at their record
    final mayChange = AppScope.of(context).session.can(_write) && e['kind'] == 'manual' && e['reversed_by'] == null;
    return infoSheet(context, '${e['memo']}', [
      hint({showDate(e['entry_date']), _kindWords[e['kind']] ?? '${e['kind']}', sourceWords(e)}.where((x) => x.isNotEmpty).join('  ·  ')),
      if (e['reversed_by'] != null) hint('This entry was reversed: a later entry cancels it.'),
      if (e['reverses_id'] != null) hint('This entry reverses an earlier one.'),
      gap(),
      for (final l in e['lines'] as List) ...[
        kv('${l['account']}  ${l['account_name']}',
            numOf(l['debit']) != 0 ? 'Dr ${rupees(l['debit'])}' : 'Cr ${rupees(l['credit'])}'),
        if (l['note'] != null) hint('${l['note']}'),
      ],
      gap(),
      kv('Amount moved', rupees(e['total'])),
      if (mayChange) ...[
        gap(14),
        Builder(
          builder: (sheet) => Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  _writeEntry(accounts, e);
                },
                child: const Text('Correct'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  _reverse(e);
                },
                child: const Text('Reverse'),
              ),
            ),
          ]),
        ),
      ],
    ]);
  }

  List<Widget> _entries(List<Map> entries, List<Map> accounts) {
    final q = _search.toLowerCase();
    final shown = entries.where((e) => '${e['memo']} ${sourceWords(e)}'.toLowerCase().contains(q)).toList();
    return [
      if (shown.isEmpty) hint('No entries.'),
      for (final e in shown)
        RowCard(
          title: '${e['memo']}',
          lines: [
            '${showDate(e['entry_date'])} · ${sourceWords(e)}',
            if (e['reversed_by'] != null) 'Reversed' else if (e['reverses_id'] != null) 'Reversal',
          ],
          trailing: Text(rupees(e['total'])),
          onTap: () => _openEntry(e, accounts),
        ),
      if (entries.length >= _pages * _page)
        OutlinedButton(onPressed: () => setState(() => _pages++), child: const Text('Show more entries')),
    ];
  }

  Future<void> _openLedger(Map account) async {
    final api = AppScope.of(context).session.api;
    Map? l;
    await guard(context, () async => l = await api.getJson('/finance/ledger/${account['code']}', _fromTo) as Map);
    final ledger = l;
    if (ledger == null || !mounted) return;
    await infoSheet(context, '${ledger['code']}  ${ledger['name']}', [
      hint('${ledger['date_from'] == null ? 'the beginning' : showDate(ledger['date_from'])} to ${ledger['date_to'] == null ? 'today' : showDate(ledger['date_to'])}'),
      kv('Opening balance', rupees(ledger['opening_balance'])),
      gap(),
      for (final x in ledger['lines'] as List)
        RowCard(
          title: '${x['memo']}',
          lines: [
            showDate(x['entry_date']),
            numOf(x['debit']) != 0 ? 'Debit ${rupees(x['debit'])}' : 'Credit ${rupees(x['credit'])}',
          ],
          trailing: Text(rupees(x['balance'])),
        ),
      kv('Closing balance', rupees(ledger['closing_balance']), color: brandBrown),
    ]);
  }

  List<Widget> _chart(List<Map> accounts, Map balances) {
    final q = _search.toLowerCase();
    return [
      for (final a in accounts.where((a) => '${a['code']} ${a['name']}'.toLowerCase().contains(q)))
        RowCard(
          title: '${a['name']}${a['is_active'] == false ? '  (switched off)' : ''}',
          lines: ['${a['code']} · ${a['type']}'],
          trailing: Text(balances.containsKey(a['code']) ? rupees(balances[a['code']]) : ''),
          onTap: () => _openLedger(a),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    final views = [
      ('Profit and loss', 'pnl'),
      if (s.can(_balanceRight)) ('Balance sheet', 'balance'),
      ('Trial balance', 'trial'),
      ('Entries', 'entries'),
      ('Accounts', 'accounts'),
    ];
    return Screen(
      title: 'Accounts',
      subtitle: 'The books',
      fab: _view == 'entries' && s.can(_write)
          ? addFab('New entry', () async {
              var accounts = <Map>[];
              await guard(context, () async => accounts = (await s.api.getJson('/finance/accounts') as List).cast<Map>());
              if (accounts.isNotEmpty && mounted) await _writeEntry(accounts);
            })
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<String>(
              key: ValueKey(_period),
              initialValue: _period,
              decoration: InputDecoration(
                  labelText: _period == 'custom' ? '${showDate(_range.$1)} to ${showDate(_range.$2)}' : 'Period'),
              items: [for (final p in _periodChoices) DropdownMenuItem(value: p.$2, child: Text(p.$1))],
              onChanged: (v) => v == null ? null : _periodChosen(v),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final v in views)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, top: 8),
                    child: ChoiceChip(
                      label: Text(v.$1),
                      selected: _view == v.$2,
                      onSelected: (_) => setState(() {
                        _view = v.$2;
                        _search = '';
                      }),
                    ),
                  ),
              ]),
            ),
            if (_view == 'entries')
              Wrap(spacing: 8, children: [
                for (final k in _kinds)
                  FilterChip(
                    label: Text(k.$1),
                    selected: _kind == k.$2,
                    onSelected: (_) => setState(() {
                      _kind = k.$2;
                      _pages = 1;
                    }),
                  ),
              ]),
            if (_view == 'entries' || _view == 'accounts') ...[
              gap(8),
              KeyedSubtree(
                key: ValueKey(_view),
                child: searchBox((v) => setState(() => _search = v), _view == 'entries' ? 'Search what happened' : 'Search by code or name'),
              ),
            ],
          ]),
        ),
        Expanded(
          child: Loader<_Books>(
            key: ValueKey((_view, _range, _kind, _pages, _round)),
            load: _load,
            builder: (c, books, _) {
              final (status, ok) = ledgerStatus(books.recon, books.closing);
              return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
                if (status.isNotEmpty) ...[
                  Text(status, style: TextStyle(fontSize: 12, color: ok ? okGreen : brandGold)),
                  gap(),
                ],
                ...switch (_view) {
                  'pnl' => _profitAndLoss(books.data as Map),
                  'balance' => _balanceSheet(books.data as Map),
                  'trial' => _trialBalance(books.data as Map),
                  'entries' => _entries(books.data as List<Map>, books.accounts),
                  _ => _chart(books.accounts, books.data as Map),
                },
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

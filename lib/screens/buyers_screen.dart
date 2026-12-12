import 'package:flutter/material.dart';

import '../dues.dart';
import '../kit.dart';
import '../theme.dart';
import '../whatsapp.dart';

/// Buyers: the customer list, searchable; add, edit, delete.
class BuyersScreen extends StatefulWidget {
  const BuyersScreen({super.key});
  @override
  State<BuyersScreen> createState() => _BuyersScreenState();
}

class _BuyersScreenState extends State<BuyersScreen> {
  String _q = '';
  int _gen = 0;
  bool _owingOnly = false;

  List<F> _fields([Map? c]) => [
        F('name', 'Name', initial: c?['name'], required: true, hint: 'e.g. Ramesh Kumar'),
        F('phone', 'Phone', initial: c?['phone']),
        F('address', 'Address', initial: c?['address']),
      ];

  Future<void> _save([Map? c]) async {
    final v = await showForm(context, c == null ? 'Add buyer' : 'Edit buyer', _fields(c));
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(
        context,
        () async => c == null
            ? api.postJson('/customers', v)
            : api.putJson('/customers/${c['id']}', v),
        done: 'Saved')) {
      setState(() => _gen++);
    }
  }

  Future<void> _delete(Map c) async {
    if (!await confirm(context, 'Delete buyer', 'Delete ${c['name']}?', ok: 'Delete') || !mounted) return;
    if (await guard(context, () async => AppScope.of(context).session.api.deleteJson('/customers/${c['id']}'),
        done: 'Deleted')) {
      setState(() => _gen++);
    }
  }

  /// One buyer who owes: how much, since when, and a reminder (they press send).
  Widget _owingCard(Map r, Owed owed) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: RowCard(
          title: '${r['name']}',
          lines: [
            '${r['phone'] ?? ''}',
            '${owed.bills.length} unpaid ${owed.bills.length == 1 ? 'bill' : 'bills'} · open ${owed.days} days',
          ],
          trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(rupees(owed.total), style: const TextStyle(fontWeight: FontWeight.w600, color: badRed)),
            TextButton(
              onPressed: () => openWhatsApp(context, r['phone'] as String?, reminderText(r['name'], owed)),
              child: const Text('Remind'),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final canEdit = session.can('sales:customer:write');
    return Screen(
      title: 'Buyers',
      fab: canEdit ? addFab('Add buyer', _save) : null,
      body: Loader<(List, List)>(
        key: ValueKey('$_gen$_owingOnly'),
        // the bills are fetched only when asked who owes
        load: (api) async => (await api.allRows('/customers'), _owingOnly ? await api.allRows('/sales') : const []),
        builder: (c, data, reload) {
          final (rows, sales) = data;
          final dues = duesByCustomer(sales);
          final q = _q.toLowerCase();
          final shown = (_owingOnly ? owing(rows, dues) : rows.cast<Map>())
              .where((r) => '${r['name']}'.toLowerCase().contains(q) || '${r['phone'] ?? ''}'.contains(q))
              .toList();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            searchBox((v) => setState(() => _q = v), 'Search by name or phone'),
            if (session.can('sales:sale:read'))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Only those who owe money'),
                value: _owingOnly,
                onChanged: (v) => setState(() => _owingOnly = v),
              ),
            gap(12),
            if (_owingOnly && shown.isNotEmpty)
              hint('${rupees(shown.fold<double>(0, (t, r) => t + dues['${r['id']}']!.total))} to collect, longest unpaid first.'),
            if (shown.isEmpty) hint(_owingOnly ? 'Nobody here owes money.' : 'No buyers found.'),
            if (_owingOnly)
              for (final r in shown) _owingCard(r, dues['${r['id']}']!),
            for (final r in _owingOnly ? const <Map>[] : shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${r['name']}',
                  lines: ['${r['phone'] ?? ''}', '${r['address'] ?? ''}'],
                  onTap: canEdit
                      ? () => actionSheet(context, '${r['name']}', [
                            ('Edit', () => _save(r)),
                            ('Delete', () => _delete(r)),
                          ])
                      : null,
                ),
              ),
          ]);
        },
      ),
    );
  }
}

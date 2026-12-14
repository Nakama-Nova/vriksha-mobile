import 'package:flutter/material.dart';

import '../dues.dart';
import '../kit.dart';
import '../theme.dart';
import '../whatsapp.dart';
import '../lang.dart';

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
        F('name', 'Name'.tr, initial: c?['name'], required: true, hint: 'e.g. Ramesh Kumar'.tr),
        F('phone', 'Phone'.tr, initial: c?['phone']),
        F('address', 'Address'.tr, initial: c?['address']),
      ];

  Future<void> _save([Map? c]) async {
    final v = await showForm(context, c == null ? 'Add buyer'.tr : 'Edit buyer'.tr, _fields(c));
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(
        context,
        () async => c == null
            ? api.postJson('/customers', v)
            : api.putJson('/customers/${c['id']}', v),
        done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _delete(Map c) async {
    if (!await confirm(context, 'Delete buyer'.tr, 'Delete {0}?'.trf([c['name']]), ok: 'Delete'.tr) || !mounted) return;
    if (await guard(context, () async => AppScope.of(context).session.api.deleteJson('/customers/${c['id']}'),
        done: 'Deleted'.tr)) {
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
            '{0} unpaid {1} · open {2} days'.trf([owed.bills.length, owed.bills.length == 1 ? 'bill'.tr : 'bills'.tr, owed.days]),
          ],
          trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(rupees(owed.total), style: const TextStyle(fontWeight: FontWeight.w600, color: badRed)),
            TextButton(
              onPressed: () => openWhatsApp(context, r['phone'] as String?, reminderText(r['name'], owed)),
              child: Text('Remind'.tr),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final canEdit = session.can('sales:customer:write');
    return Screen(
      title: 'Buyers'.tr,
      fab: canEdit ? addFab('Add buyer'.tr, _save) : null,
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
            searchBox((v) => setState(() => _q = v), 'Search by name or phone'.tr),
            if (session.can('sales:sale:read'))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Only those who owe money'.tr),
                value: _owingOnly,
                onChanged: (v) => setState(() => _owingOnly = v),
              ),
            gap(12),
            if (_owingOnly && shown.isNotEmpty)
              hint('{0} to collect, longest unpaid first.'.trf([rupees(shown.fold<double>(0, (t, r) => t + dues['${r['id']}']!.total))])),
            if (shown.isEmpty) hint(_owingOnly ? 'Nobody here owes money.'.tr : 'No buyers found.'.tr),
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
                            ('Edit'.tr, () => _save(r)),
                            ('Delete'.tr, () => _delete(r)),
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

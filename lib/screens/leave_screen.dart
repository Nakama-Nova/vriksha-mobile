import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'places_screen.dart' show qtyText;
import '../lang.dart';

Map<String, String> get _statusWords => {'pending': 'Waiting'.tr, 'approved': 'Approved'.tr, 'rejected': 'Not approved'.tr, 'cancelled': 'Cancelled'.tr};

String leaveStatusWord(Object? s) => _statusWords['$s'] ?? '${s ?? ''}';

/// "Casual: 8 left of 12", or "Unpaid: no limit (2 taken)", as on the desktop.
String balanceText(Map b) {
  if (b['left'] == null) return '{0}: no limit ({1} taken)'.trf([b['name'], qtyText(b['used'])]);
  final of = numOf(b['yearly_days']) > 0 ? ' of {0}'.trf([qtyText(b['yearly_days'])]) : '';
  return '{0}: {1} left{2}'.trf([b['name'], qtyText(b['left']), of]);
}

/// Waiting requests first, then by the first day.
List<Map> sortRequests(List rows) => rows.cast<Map>().toList()
  ..sort((a, b) {
    final waiting = (a['status'] == 'pending' ? 0 : 1) - (b['status'] == 'pending' ? 0 : 1);
    return waiting != 0 ? waiting : '${a['from_date']}'.compareTo('${b['from_date']}');
  });

/// Nobody decides their own leave.
bool mayDecide(Map r, String me, bool approver) => approver && r['status'] == 'pending' && '${r['user_id']}' != me;

bool mayCancel(Map r, String me) =>
    '${r['user_id']}' == me && (r['status'] == 'pending' || r['status'] == 'approved');

/// The request to send for what was filled in; null when the last day is before the first.
/// A half day only counts for a single day.
Map<String, Object?>? leaveBody(Map<String, Object?> v) {
  final from = '${v['from_date']}', to = '${v['to_date']}';
  if (to.compareTo(from) < 0) return null;
  return {
    'leave_type_id': v['leave_type_id'],
    'from_date': from,
    'to_date': to,
    if (v['half_day'] == true && from == to) 'half_day': true,
    'reason': ?v['reason'],
  };
}

typedef _Leave = ({bool on, String me, List balances, List<Map> requests});

/// Leave. Everyone sees their balances and can ask for leave; the people who approve also see
/// everyone's requests. The rules (overlaps, balances, who may decide) live on the server.
class LeaveScreen extends StatefulWidget {
  const LeaveScreen({super.key});
  @override
  State<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends State<LeaveScreen> {
  int _gen = 0;

  Future<_Leave> _load(ApiClient api) async {
    try {
      final balances = await api.getJson('/leave/balances/me') as List;
      final requests = sortRequests(await api.getJson('/leave/requests') as List);
      final me = '${(await api.getJson('/auth/me') as Map)['id']}';
      return (on: true, me: me, balances: balances, requests: requests);
    } on ApiException catch (e) {
      if (e.status != 404) rethrow; // 404: an older server with no leave yet
      return (on: false, me: '', balances: const [], requests: <Map>[]);
    }
  }

  Future<void> _change(Future<dynamic> Function() call, String done) async {
    if (await guard(context, () async => await call(), done: done) && mounted) setState(() => _gen++);
  }

  Future<void> _ask() async {
    final api = AppScope.of(context).session.api;
    var types = <Map>[];
    if (!await guard(context, () async => types = (await api.getJson('/leave/types') as List).cast<Map>()) || !mounted) {
      return;
    }
    if (types.isEmpty) return snack(context, 'There is no kind of leave to choose yet.'.tr);
    final v = await showForm(context, 'Ask for leave'.tr, [
      F('leave_type_id', 'Kind'.tr, kind: K.choice, initial: types.first['id'], required: true, choices: [
        for (final t in types) ('${t['name']}${t['paid'] == false ? ' (unpaid)'.tr : ''}', t['id']),
      ]),
      F('from_date', 'From'.tr, kind: K.date),
      F('to_date', 'To'.tr, kind: K.date),
      F('half_day', 'Half day (for a single day)'.tr, kind: K.flag),
      F('reason', 'Reason (optional)'.tr),
    ], ok: 'Ask for leave'.tr);
    if (v == null || !mounted) return;
    final body = leaveBody(v);
    if (body == null) return snack(context, 'The last day is before the first day.'.tr);
    await _change(() => api.postJson('/leave/requests', body), 'Leave asked for'.tr);
  }

  /// Before approving, say what that person has left of that kind (if we may see it).
  Future<void> _approve(Map r) async {
    final s = AppScope.of(context).session;
    var left = '';
    if (s.can('leave:balance:read_all')) {
      try {
        final rows = await s.api.getJson('/leave/balances', {'user_id': '${r['user_id']}'}) as List;
        for (final b in rows.cast<Map>()) {
          if (b['leave_type_id'] == r['leave_type_id']) left = '\n\n${balanceText(b)}';
        }
      } on ApiException {
        // the request itself is enough to decide on
      }
    }
    if (!mounted) return;
    final ok = await confirm(context, 'Approve leave?'.tr, '${r['user_name'] ?? 'They'.tr}: ${_what(r)}$left', ok: 'Approve'.tr);
    if (!ok || !mounted) return;
    await _change(() => s.api.postJson('/leave/requests/${r['id']}/approve', <String, Object?>{}), 'Approved'.tr);
  }

  Future<void> _reject(Map r) async {
    final v = await showForm(context, 'Not approve'.tr, [F('note', 'Tell them why'.tr, required: true)], ok: 'Not approve'.tr);
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    await _change(() => api.postJson('/leave/requests/${r['id']}/reject', {'note': v['note']}), 'Not approved'.tr);
  }

  Future<void> _cancel(Map r) async {
    if (!await confirm(context, 'Cancel your request?'.tr, _what(r), ok: 'Cancel it'.tr) || !mounted) return;
    final api = AppScope.of(context).session.api;
    await _change(() => api.postJson('/leave/requests/${r['id']}/cancel'), 'Request cancelled'.tr);
  }

  String _what(Map r) {
    final days = '{0} day(s)'.trf([qtyText(r['days'])]);
    final when = r['from_date'] == r['to_date'] ? showDate(r['from_date']) : '{0} to {1}'.trf([showDate(r['from_date']), showDate(r['to_date'])]);
    return '${r['leave_type_name'] ?? 'Leave'.tr}, $when, $days';
  }

  void _open(Map r, String me) {
    final decide = mayDecide(r, me, AppScope.of(context).session.can('leave:request:approve'));
    final cancel = mayCancel(r, me);
    if (!decide && !cancel) return;
    actionSheet(context, '${r['user_name'] ?? 'Leave'.tr}', [
      if (decide) ('Approve'.tr, () => _approve(r)),
      if (decide) ('Not approve'.tr, () => _reject(r)),
      if (cancel) ('Cancel my request'.tr, () => _cancel(r)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    final approver = s.can('leave:request:approve');
    return Screen(
      title: 'Leave'.tr,
      fab: s.can('leave:request:create') ? addFab('Ask for leave'.tr, _ask) : null,
      body: Loader<_Leave>(
        key: ValueKey(_gen),
        load: _load,
        builder: (c, d, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          if (!d.on)
            hint('Leave is not switched on at the server yet. It appears here once the server is updated.'.tr)
          else ...[
            hint(approver
                ? 'Waiting requests are at the top. Tap one to approve or not approve.'.tr
                : 'Ask for leave here; a manager approves it. Approved leave shows on the attendance sheet.'.tr),
            if (d.balances.isNotEmpty) heading('Your leave'.tr),
            for (final b in d.balances.cast<Map>()) Text(balanceText(b)),
            heading('Requests'.tr),
            if (d.requests.isEmpty) hint('No requests yet.'.tr),
            for (final r in d.requests)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${r['user_id']}' == d.me ? 'You'.tr : '${r['user_name'] ?? ''}',
                  lines: [
                    _what(r),
                    '${r['reason'] ?? ''}',
                    if (r['decision_note'] != null) 'Note: {0}'.trf([r['decision_note']]),
                  ],
                  trailing: StatusChip(
                      leaveStatusWord(r['status']),
                      switch ('${r['status']}') { 'approved' => okGreen, 'rejected' => badRed, 'pending' => brandGold, _ => textMuted }),
                  onTap: () => _open(r, d.me),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

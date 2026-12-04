import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'places_screen.dart' show qtyText;

const _statusWords = {'pending': 'Waiting', 'approved': 'Approved', 'rejected': 'Not approved', 'cancelled': 'Cancelled'};

String leaveStatusWord(Object? s) => _statusWords['$s'] ?? '${s ?? ''}';

/// "Casual: 8 left of 12", or "Unpaid: no limit (2 taken)", as on the desktop.
String balanceText(Map b) {
  if (b['left'] == null) return '${b['name']}: no limit (${qtyText(b['used'])} taken)';
  final of = numOf(b['yearly_days']) > 0 ? ' of ${qtyText(b['yearly_days'])}' : '';
  return '${b['name']}: ${qtyText(b['left'])} left$of';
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
    if (types.isEmpty) return snack(context, 'There is no kind of leave to choose yet.');
    final v = await showForm(context, 'Ask for leave', [
      F('leave_type_id', 'Kind', kind: K.choice, initial: types.first['id'], required: true, choices: [
        for (final t in types) ('${t['name']}${t['paid'] == false ? ' (unpaid)' : ''}', t['id']),
      ]),
      const F('from_date', 'From', kind: K.date),
      const F('to_date', 'To', kind: K.date),
      const F('half_day', 'Half day (for a single day)', kind: K.flag),
      const F('reason', 'Reason (optional)'),
    ], ok: 'Ask for leave');
    if (v == null || !mounted) return;
    final body = leaveBody(v);
    if (body == null) return snack(context, 'The last day is before the first day.');
    await _change(() => api.postJson('/leave/requests', body), 'Leave asked for');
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
    final ok = await confirm(context, 'Approve leave?', '${r['user_name'] ?? 'They'}: ${_what(r)}$left', ok: 'Approve');
    if (!ok || !mounted) return;
    await _change(() => s.api.postJson('/leave/requests/${r['id']}/approve', <String, Object?>{}), 'Approved');
  }

  Future<void> _reject(Map r) async {
    final v = await showForm(context, 'Not approve', [const F('note', 'Tell them why', required: true)], ok: 'Not approve');
    if (v == null || !mounted) return;
    final api = AppScope.of(context).session.api;
    await _change(() => api.postJson('/leave/requests/${r['id']}/reject', {'note': v['note']}), 'Not approved');
  }

  Future<void> _cancel(Map r) async {
    if (!await confirm(context, 'Cancel your request?', _what(r), ok: 'Cancel it') || !mounted) return;
    final api = AppScope.of(context).session.api;
    await _change(() => api.postJson('/leave/requests/${r['id']}/cancel'), 'Request cancelled');
  }

  String _what(Map r) {
    final days = '${qtyText(r['days'])} day(s)';
    final when = r['from_date'] == r['to_date'] ? showDate(r['from_date']) : '${showDate(r['from_date'])} to ${showDate(r['to_date'])}';
    return '${r['leave_type_name'] ?? 'Leave'}, $when, $days';
  }

  void _open(Map r, String me) {
    final decide = mayDecide(r, me, AppScope.of(context).session.can('leave:request:approve'));
    final cancel = mayCancel(r, me);
    if (!decide && !cancel) return;
    actionSheet(context, '${r['user_name'] ?? 'Leave'}', [
      if (decide) ('Approve', () => _approve(r)),
      if (decide) ('Not approve', () => _reject(r)),
      if (cancel) ('Cancel my request', () => _cancel(r)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).session;
    final approver = s.can('leave:request:approve');
    return Screen(
      title: 'Leave',
      fab: s.can('leave:request:create') ? addFab('Ask for leave', _ask) : null,
      body: Loader<_Leave>(
        key: ValueKey(_gen),
        load: _load,
        builder: (c, d, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          if (!d.on)
            hint('Leave is not switched on at the server yet. It appears here once the server is updated.')
          else ...[
            hint(approver
                ? 'Waiting requests are at the top. Tap one to approve or not approve.'
                : 'Ask for leave here; a manager approves it. Approved leave shows on the attendance sheet.'),
            if (d.balances.isNotEmpty) heading('Your leave'),
            for (final b in d.balances.cast<Map>()) Text(balanceText(b)),
            heading('Requests'),
            if (d.requests.isEmpty) hint('No requests yet.'),
            for (final r in d.requests)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${r['user_id']}' == d.me ? 'You' : '${r['user_name'] ?? ''}',
                  lines: [
                    _what(r),
                    '${r['reason'] ?? ''}',
                    if (r['decision_note'] != null) 'Note: ${r['decision_note']}',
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

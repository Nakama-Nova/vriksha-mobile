import 'package:flutter/material.dart';

import '../session.dart';
import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'documents_page.dart';
import 'extra_roles_page.dart';
import '../lang.dart';
import 'workshop_screens.dart';
import 'people_extras.dart';
import 'visiting_card.dart';

List<(String, Object?)> get _roles => <(String, Object?)>[
  ('Owner'.tr, 'owner'),
  ('Manager'.tr, 'manager'),
  ('Sales'.tr, 'sales'),
  ('Achari (carpenter)'.tr, 'achari'),
  ('Artisan'.tr, 'artisan'),
  ('Worker'.tr, 'worker'),
];
final roleWords = {for (final r in _roles) r.$2 as String: r.$1};
const _minPassword = 8;

/// Change your own password (reachable from More, for every role).
Future<void> changeMyPassword(BuildContext context) async {
  final v = await showForm(context, 'My password'.tr, [
    F('current', 'Current password'.tr, kind: K.password, required: true),
    F('new', 'New password (8 or more characters)'.tr, kind: K.password, required: true),
    F('repeat', 'Repeat new password'.tr, kind: K.password, required: true),
  ]);
  if (v == null || !context.mounted) return;
  if ('${v['new']}'.length < _minPassword) return snack(context, 'Use at least {0} characters.'.trf([_minPassword]));
  if (v['new'] != v['repeat']) return snack(context, 'The two new passwords are not the same.'.tr);
  final api = AppScope.of(context).session.api;
  await guard(context, () async {
    final r = await api.postJson('/auth/me/password', {'current_password': v['current'], 'new_password': v['new']});
    // every older sign-in just ended: keep the new one, so this phone stays signed in
    if (r is Map && r['access_token'] is String) {
      await SessionStore.keep(r['access_token'] as String, r['refresh_token'] as String?);
    }
  }, done: 'Password changed'.tr);
}

/// Staff accounts (owner only): add, edit, switch on/off, reset a password.
class StaffScreen extends StatefulWidget {
  const StaffScreen({super.key});
  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  int _gen = 0;

  Future<void> _invite(Map u) async {
    if (!await confirm(context, 'Send a code?'.tr, 'An email goes to {0} with a fresh code to set the password.'.trf([u['username']]), ok: 'Send'.tr) || !mounted) return;
    final api = AppScope.of(context).session.api;
    await guard(context, () async => api.postJson('/auth/users/${u['id']}/send-invite'), done: 'Sent'.tr);
  }

  /// Which shift this person works.
  Future<void> _shift(Map u) async {
    final api = AppScope.of(context).session.api;
    List shifts = [];
    if (!await guard(context, () async => shifts = (await api.getJson('/shifts') as List?) ?? []) || !mounted) return;
    final v = await showForm(context, 'Shift of {0}'.trf([u['username']]), [
      F('shift_id', 'Shift'.tr, kind: K.choice, initial: u['shift_id'], choices: [
        ('(none)'.tr, null),
        for (final x in shifts.cast<Map>()) ('${x['name']} ${'${x['start_time']}'.substring(0, 5)}-${'${x['end_time']}'.substring(0, 5)}', x['id']),
      ]),
    ]);
    if (v == null || !mounted) return;
    if (await guard(context, () async => api.putJson('/people/users/${u['id']}/shift', {'shift_id': v['shift_id']}), done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  /// The last working day; the account goes off the day after. The server answers with what is still owed.
  Future<void> _leaving(Map u) async {
    final api = AppScope.of(context).session.api;
    final v = await showForm(context, 'Last working day of {0}'.trf([u['username']]), [
      F('last_working_date', 'Last working day'.tr, kind: K.date, required: true),
      F('note', 'Note'.tr),
    ], about: 'The account is switched off the day after.'.tr, ok: 'Set'.tr);
    if (v == null || !mounted) return;
    Map r = {};
    if (await guard(context, () async => r = await api.postJson('/people/users/${u['id']}/offboard', {
          'last_working_date': v['last_working_date'],
          if ('${v['note'] ?? ''}'.isNotEmpty) 'note': v['note'],
        }) as Map) &&
        mounted) {
      setState(() => _gen++);
      await infoSheet(context, 'Settlement'.tr, [
        kv('Last working day'.tr, showDate(r['last_working_date'])),
        kv('Account off from'.tr, showDate(r['deactivates_on'])),
        kv('Daily wages not yet paid'.tr, rupees(r['pending_daily'])),
        kv('Piece work, overtime, bonus'.tr, rupees(r['pending_extras'])),
        kv('Advance they owe'.tr, rupees(r['advance_balance'])),
        kv('To pay them'.tr, rupees(r['net_to_pay']), color: okGreen),
      ]);
    }
  }

  Future<void> _twoStepOff(Map u) async {
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.postJson('/auth/users/${u['id']}/two-step/off', {}),
        done: 'Turned off. They sign in with just their password.'.tr)) {
      setState(() => _gen++);
    }
  }
  String? _me;
  List<(String, Object?)> _choices = _roles; // the server's roles, custom ones too

  Future<void> _save([Map? u]) async {
    final adding = u == null;
    final v = await showForm(context, adding ? 'Add staff'.tr : 'Edit {0}'.trf([u['username']]), [
      if (adding) F('username', 'Username'.tr, required: true),
      F('full_name', 'Name'.tr, initial: u?['full_name']),
      F('email', 'Email'.tr, initial: u?['email'], required: true),
      F('phone', 'Phone'.tr, initial: u?['phone']),
      if (u == null || u['id'] != _me)
        F('role', 'Role'.tr, kind: K.choice, initial: u?['role'] ?? 'worker', choices: [
          ..._choices,
          if (u != null && !_choices.any((c) => c.$2 == u['role'])) ('${u['role']}', u['role']),
        ]),
      F('base_daily_wage', 'Daily wage'.tr, kind: K.money, initial: u?['base_daily_wage']),
      F('overtime_rate_per_hour', 'Overtime rate per hour'.tr, kind: K.money, initial: u?['overtime_rate_per_hour']),
      if (adding) F('password', 'Password (8 or more characters)'.tr, kind: K.password, required: true),
    ]);
    if (v == null || !mounted) return;
    if (!'${v['email']}'.contains('@')) return snack(context, 'Enter a valid email.'.tr);
    if (adding && '${v['password']}'.length < _minPassword) return snack(context, 'Use at least {0} characters.'.trf([_minPassword]));
    final body = {...v, 'base_daily_wage': v['base_daily_wage'] ?? 0};
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => adding ? api.postJson('/auth/register', body) : api.patchJson('/auth/users/${u['id']}', body),
        done: 'Saved'.tr)) {
      setState(() => _gen++);
    }
  }

  Future<void> _reset(Map u) async {
    final v = await showForm(context, 'New password for {0}'.trf([u['username']]),
        [F('password', 'New password (8 or more characters)'.tr, kind: K.password, required: true)],
        ok: 'Reset'.tr);
    if (v == null || !mounted) return;
    if ('${v['password']}'.length < _minPassword) return snack(context, 'Use at least {0} characters.'.trf([_minPassword]));
    final api = AppScope.of(context).session.api;
    await guard(context, () async => api.postJson('/auth/users/${u['id']}/reset-password', {'new_password': v['password']}),
        done: 'Password reset'.tr);
  }

  Future<void> _toggle(Map u) async {
    final off = u['is_active'] == true;
    if (!await confirm(context, off ? 'Switch off'.tr : 'Switch on'.tr,
            off ? '{0} will no longer be able to sign in.'.trf([u['username']]) : '{0} can sign in again.'.trf([u['username']])) ||
        !mounted) {
      return;
    }
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.patchJson('/auth/users/${u['id']}', {'is_active': !off}))) {
      setState(() => _gen++);
    }
  }

  /// Roles are edited on the server, so offer what it has; keep the built-in list if we may
  /// not read them.
  Future<void> _loadRoles(ApiClient api) async {
    try {
      final rows = (await api.getJson('/iam/roles') as List).cast<Map>();
      if (rows.isNotEmpty) _choices = [for (final r in rows) ('${r['label']}', r['key'])];
    } on ApiException {
      _choices = _roles;
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Staff'.tr,
        fab: addFab('Add staff'.tr, _save),
        body: Loader<List>(
          key: ValueKey(_gen),
          load: (api) async {
            _me = '${(await api.getJson('/auth/me') as Map)['id']}';
            await _loadRoles(api);
            final rows = [...(await api.getJson('/auth/') as List)];
            rows.sort((a, b) => a['is_active'] == b['is_active']
                ? '${a['username']}'.compareTo('${b['username']}')
                : (a['is_active'] == true ? -1 : 1));
            return rows;
          },
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(onPressed: () => pushScoped<void>(c, const ShiftsScreen()), child: Text('Shifts and holidays'.tr)),
              OutlinedButton(onPressed: () => pushScoped<void>(c, const TeamTreePage()), child: Text('Who reports to whom'.tr)),
              if (AppScope.of(c).session.can('activity:log:read'))
                OutlinedButton(onPressed: () => pushScoped<void>(c, const DevicesPage()), child: Text('Computers and phones'.tr)),
            ]),
            gap(12),
            for (final u in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: '${u['full_name'] ?? u['username']}${u['id'] == _me ? '  (you)'.tr : ''}',
                  lines: [
                    '${u['username']} · ${{for (final r in _choices) r.$2: r.$1}[u['role']] ?? u['role']}',
                    '${u['phone'] ?? ''}',
                    'Daily wage {0}'.trf([rupees(u['base_daily_wage'], dp: 0)]),
                  ],
                  trailing: u['is_active'] == true ? StatusChip('Active'.tr, okGreen) : StatusChip('Switched off'.tr, textMuted),
                  onTap: () => actionSheet(context, '${u['username']}', [
                    ('Edit'.tr, () => _save(u)),
                    ('Reset password'.tr, () => _reset(u)),
                    if (u['two_step'] == true &&
                        u['id'] != _me &&
                        AppScope.of(context).session.can('people:user:reset_password'))
                      ('Turn off two-step (lost phone)'.tr, () => _twoStepOff(u)),
                    if (u['id'] != _me && AppScope.of(context).session.can('iam:user_role:assign'))
                      ('Extra roles'.tr, () => pushScoped<void>(context, ExtraRolesPage(user: u, roles: _choices))),
                    if (AppScope.of(context).session.can('people:user:read_documents'))
                      ('Documents'.tr, () => pushScoped<void>(context, DocumentsPage(user: u))),
                    if (u['id'] == _me || AppScope.of(context).session.can('people:user:id_card'))
                      ('ID card'.tr, () => openPdf(context, '/people/users/${u['id']}/id-card.pdf', 'id-card-${u['username']}')),
                    if (u['id'] != _me && AppScope.of(context).session.can('people:user:update'))
                      ('Cards and chips'.tr, () => pushScoped<void>(context, CredentialsPage(user: u))),
                    if (u['id'] != _me && u['is_active'] == true && AppScope.of(context).session.can('people:user:invite'))
                      ('Send a new sign-in code by email'.tr, () => _invite(u)),
                    if (AppScope.of(context).session.can('shifts:shift:manage')) ('Shift'.tr, () => _shift(u)),
                    if (u['id'] != _me && AppScope.of(context).session.can('people:user:offboard'))
                      ('Last working day (leaving)'.tr, () => _leaving(u)),
                    if (AppScope.of(context).session.can('people:user:id_card'))
                      ('Visiting card'.tr, () => visitingCard(context, u)),
                    if (u['id'] != _me) (u['is_active'] == true ? 'Switch off'.tr : 'Switch on'.tr, () => _toggle(u)),
                  ]),
                ),
              ),
          ]),
        ),
      );
}

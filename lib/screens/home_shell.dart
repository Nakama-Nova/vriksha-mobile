import 'dart:async';

import 'package:flutter/material.dart';

import '../alerts.dart';
import '../kit.dart';
import '../live.dart';
import '../modules.dart';
import '../notices.dart';
import '../session.dart';
import '../shop_status.dart';
import '../theme.dart';
import 'about_screen.dart';
import 'notices_screen.dart';
import 'update_prompt.dart';
import 'task_detail_screen.dart';
import 'staff_screen.dart' show changeMyPassword;
import 'two_step.dart';
import '../lang.dart';

// The desktop's sidebar colours (ui/theme.py).
const _sideBg = brandBrown;
const _sideHover = Color(0xFF6E3A12);
const _sideActive = Color(0xFF7A4620);
const _sideText = lineColor;

/// Alerts is not one of the desktop's screens: every role has it, after the desktop's.
const _alerts = 'alerts';

/// The floating bar under every screen: Home, the first three of these this person has,
/// and More (the full menu).
const _barIcons = <String, IconData>{
  'home': Icons.home_rounded,
  'tasks': Icons.task_alt,
  'bill': Icons.receipt_long,
  'orders': Icons.assignment_outlined,
  'stock': Icons.inventory_2_outlined,
  'workforce': Icons.event_available,
  'lab': Icons.view_in_ar,
  'history': Icons.history,
  'restoration': Icons.account_balance_outlined,
  'wages': Icons.payments_outlined,
  'leave': Icons.event_note,
};

/// The desktop's window as a phone: the same sidebar (brand header, the same screens in
/// the same order, shown or hidden by role, Alerts, My account, About, Sign Out) in a slide-out
/// menu, with the chosen screen filling the page and a bar of shortcuts under it.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.session, required this.onSignOut, this.status});
  final Session session;
  final VoidCallback onSignOut;
  final ShopStatus? status; // tests pass their own

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _scaffold = GlobalKey<ScaffoldState>();
  String _id = 'home';
  String _menuQuery = '';
  // A screen is built the first time it is opened and then kept, so signing in never
  // waits on every screen's data at once.
  final _opened = <String>{'home'};
  late final ShopStatus _status;
  late final bool _ownsStatus;
  final _pulses = <String, Pulse>{};
  late final _live = LiveRefresh(showing: () => _id, busy: _busy, reload: (id) => _pulses[id]?.beat());

  List<Module> get _allowed => [for (final m in modules) if (widget.session.allows(m.id)) m];

  @override
  void initState() {
    super.initState();
    _ownsStatus = widget.status == null;
    _status = widget.status ??
        ShopStatus(widget.session, onFresh: _showFresh, onTopics: (topics) => _live.heard(topics, _opened));
    if (_ownsStatus) unawaited(_start());
  }

  Future<void> _start() async {
    try {
      // a tap on a notification opens the right screen, also when it started the app
      await SystemAlerts.instance.init(onTap: _tapped);
      final launched = await SystemAlerts.instance.launchPayload();
      if (launched != null) _tapped(launched);
    } catch (_) {
      // no notification system here: the open app still shows everything
    }
    await _status.start();
  }

  /// A reload now could pull the ground from under the person: something is on top of the
  /// screen, or they are part way through typing.
  bool _busy() {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return true;
    final typing = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();
    return typing != null && typing.textEditingValue.text.isNotEmpty;
  }

  @override
  void dispose() {
    _live.dispose();
    if (_ownsStatus) _status.dispose();
    super.dispose();
  }

  void _go(String id) {
    if (id != _alerts && !widget.session.allows(id)) return;
    setState(() {
      _id = id;
      _opened.add(id);
    });
    if (id == _alerts) _status.markRead();
    _live.shown();
  }

  /// The screen a notice is about (null: just the Alerts list).
  String? _screenFor(String? what) => switch (what) {
        'restoration' => 'restoration',
        'orders' => 'orders', // a new website order
        'stock' => 'stock',
        'journal' => 'journal', // a post waiting to be published
        'demolition' => 'demolition', // an agreement waiting for approval
        _ when what != null && (what == 'tasks' || what.startsWith('tasks:')) => 'tasks',
        _ => null,
      };

  /// A tap on a task notification opens the task itself (`tasks:<id>`).
  void _openTask(String? payload) {
    if (payload == null || !payload.startsWith('tasks:') || !widget.session.allows('tasks')) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TaskDetailScreen(session: widget.session, taskId: payload.substring(6), onSignOut: widget.onSignOut),
    ));
  }

  void _tapped(String? payload) {
    if (!mounted) return;
    final screen = _screenFor(payload);
    _go(screen != null && widget.session.allows(screen) ? screen : _alerts);
    _openTask(payload);
  }

  void _openNotice(Notice n) {
    final screen = _screenFor(n.screen);
    if (screen != null) _go(screen);
    _openTask(n.payload);
  }

  /// The app is open, so show new things as a bar instead of a system notification.
  void _showFresh(List<Notice> fresh) {
    if (!mounted) return;
    final text = fresh.length == 1 ? fresh.first.title : '{0} new notifications'.trf([fresh.length]);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        action: SnackBarAction(label: 'View'.tr, onPressed: () => _go(_alerts)),
      ));
  }

  Widget _navButton(String id, Widget label) {
    final active = id == _id;
    return InkWell(
      onTap: () {
        Navigator.pop(context); // close the menu
        _go(id);
      },
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 17),
        decoration: BoxDecoration(
          color: active ? _sideActive : null,
          border: Border(left: BorderSide(width: 3, color: active ? brandGold : Colors.transparent)),
        ),
        alignment: Alignment.centerLeft,
        child: DefaultTextStyle(
          style: TextStyle(
            fontSize: 15,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? Colors.white : _sideText,
          ),
          child: label,
        ),
      ),
    );
  }

  Widget _sectionHeading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w600, color: brandGold)),
      );

  Widget _footerButton(String text, VoidCallback onTap, {Color color = _sideText}) => InkWell(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: _sideHover))),
          child: Text(text, style: TextStyle(fontSize: 14, color: color)),
        ),
      );

  Widget _drawer(BuildContext context) => Drawer(
        backgroundColor: _sideBg,
        shape: const RoundedRectangleBorder(),
        child: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _sideHover))),
              child: Row(children: [
                // the brown-and-gold mark needs a light ground on the dark sidebar
                Container(
                  width: 52,
                  height: 52,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(color: surfaceWarm, borderRadius: BorderRadius.circular(12)),
                  child: Image.asset('assets/brand/logo-vs.png', semanticLabel: 'Vriksha Studios'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Vriksha Studios', style: serif(26, color: surfaceWarm)),
                    const SizedBox(height: 2),
                    Text('Staff desk · {0}'.trf([widget.session.username]),
                        style: const TextStyle(fontSize: 12, color: _sideText)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                onChanged: (v) => setState(() => _menuQuery = v.trim().toLowerCase()),
                style: const TextStyle(color: surfaceWarm, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Find a screen…'.tr,
                  hintStyle: const TextStyle(color: _sideText, fontSize: 13),
                  prefixIcon: const Icon(Icons.search, color: brandGold, size: 18),
                  isDense: true,
                  filled: true,
                  fillColor: _sideHover,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: brandGold, width: 1),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Builder(builder: (context) {
                final items = _menuQuery.isEmpty
                    ? _allowed
                    : [
                        for (final m in _allowed)
                          if (m.label.toLowerCase().contains(_menuQuery) ||
                              (m.section ?? '').toLowerCase().contains(_menuQuery))
                            m,
                      ];
                return ListView(padding: EdgeInsets.zero, children: [
                  for (final (i, m) in items.indexed) ...[
                    // a heading above the first screen of each group, as on the desktop
                    if (m.section != null && (i == 0 || items[i - 1].section != m.section)) _sectionHeading(m.section!),
                    _navButton(m.id, Text('${m.emoji}   ${m.label}')),
                  ],
                ]);
              }),
            ),
            // pinned under the list, so it is in reach however many screens the role has
            ListenableBuilder(
              listenable: _status,
              builder: (context, _) => _navButton(
                _alerts,
                Row(children: [
                  Flexible(child: Text('🔔   Alerts'.tr)),
                  if (_status.unread > 0) ...[
                    const SizedBox(width: 10),
                    Badge(label: Text('${_status.unread}'), backgroundColor: brandGold),
                  ],
                ]),
              ),
            ),
            _footerButton('👤  My account'.tr, () {
              Navigator.pop(context);
              actionSheet(context, 'My account'.tr, [
                ('My password'.tr, () => changeMyPassword(context)),
                ('Two-step sign-in'.tr, () => twoStepSignIn(context)),
              ]);
            }),
            _footerButton('ℹ️  About'.tr, () {
              Navigator.pop(context);
              actionSheet(context, 'About'.tr, [
                ('About Vriksha Studios'.tr, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutScreen()))),
                (
                  'Licences'.tr,
                  () => showLicensePage(
                        context: context,
                        applicationName: 'Vriksha Studios',
                        applicationLegalese: 'Copyright (c) 2026 Nakama Nova. All rights reserved. Proprietary software.'.tr,
                      )
                ),
              ]);
            }),
            _footerButton('🌐  ${'Language and text size'.tr}', () {
              Navigator.pop(context);
              showDisplaySettings(this.context);
            }),
            _footerButton('🚪  Sign Out'.tr, widget.onSignOut, color: _sideText),
          ]),
        ),
      );

  Widget _barTab(IconData icon, String label, bool selected, VoidCallback onTap, {bool dot = false}) => Semantics(
        button: true,
        selected: selected,
        child: Tooltip(
          message: label,
          child: InkWell(
            borderRadius: BorderRadius.circular(26),
            onTap: onTap,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(
                color: selected ? surfaceWarm : null,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Badge(
                  isLabelVisible: dot,
                  smallSize: 8,
                  backgroundColor: brandGold,
                  child: Icon(icon, color: selected ? brandBrown : textMuted),
                ),
                if (selected) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    // shrunk rather than cut short: a longer word must still be read
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label,
                          maxLines: 1,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: brandBrown)),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ),
      );

  Widget _bottomBar() {
    final shortcuts = [
      'home',
      ..._barIcons.keys.where((id) => id != 'home' && widget.session.allows(id)).take(3),
    ];
    final elsewhere = !shortcuts.contains(_id);
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: const Color(0x80E8DCC8)),
          boxShadow: softShadow,
        ),
        child: ListenableBuilder(
          listenable: _status,
          builder: (context, _) => Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (final id in shortcuts)
              // only the chosen tab carries its name, so only it may need to shrink
              Flexible(
                flex: id == _id ? 1 : 0,
                child: _barTab(_barIcons[id]!, modules.firstWhere((m) => m.id == id).label, id == _id, () => _go(id)),
              ),
            Flexible(
              flex: elsewhere ? 1 : 0,
              child: _barTab(Icons.grid_view_rounded, 'More'.tr, elsewhere, () => _scaffold.currentState?.openDrawer(),
                  dot: _status.unread > 0),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _updateBanner() => ListenableBuilder(
        listenable: _status,
        builder: (context, _) {
          final u = _status.update;
          if (u == null) return const SizedBox.shrink();
          return Material(
            color: const Color(0xFFFBF6EC),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                // the buttons drop to their own line when the words need the width
                child: Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(1) > 1.1 ? double.infinity : 170,
                    child: Text(
                      _status.downloadingUpdate
                          ? (_status.downloadProgress != null
                              ? 'Downloading… {0}%'.trf([(_status.downloadProgress! * 100).round()])
                              : 'Downloading…'.tr)
                          : 'Version {0} is available'.trf([u.version]),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (_status.downloadingUpdate)
                    SizedBox(
                      width: 110,
                      child: LinearProgressIndicator(value: _status.downloadProgress),
                    )
                  else ...[
                    TextButton(onPressed: () => promptAndInstallUpdate(context, _status), child: Text('Install'.tr)),
                    TextButton(onPressed: _status.putOffUpdate, child: Text('Later'.tr)),
                  ],
                ]),
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final ids = [..._allowed.map((m) => m.id), _alerts];
    return AppScope(
      session: widget.session,
      onSignOut: widget.onSignOut,
      go: _go,
      menu: () => _scaffold.currentState?.openDrawer(),
      child: Builder(
        builder: (context) => PopScope(
          // Back from any screen goes Home first, as a phone user expects.
          canPop: _id == 'home',
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _go('home');
          },
          child: Scaffold(
            key: _scaffold,
            drawer: _drawer(context),
            bottomNavigationBar: _bottomBar(),
            body: Column(children: [
              _updateBanner(),
              Expanded(
                child: IndexedStack(
                  index: ids.indexOf(_id),
                  children: [
                    for (final m in _allowed)
                      _opened.contains(m.id)
                          ? LiveSignal(changes: _pulses[m.id] ??= Pulse(), child: m.build(context))
                          : const SizedBox.shrink(),
                    NoticesScreen(status: _status, onOpen: _openNotice),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

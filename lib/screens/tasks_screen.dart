import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../session.dart';
import '../tasks.dart';
import '../theme.dart';
import '../widgets.dart';
import 'new_task_screen.dart';
import 'task_detail_screen.dart';
import '../lang.dart';

Color priorityColor(String p) => switch (p) {
      'urgent' => badRed,
      'high' => brandGold,
      _ => textMuted,
    };

Color columnColor(String status) => switch (status) {
      'blocked' => badRed,
      'review' => brandGold,
      'done' => okGreen,
      'in_progress' => brandBrown,
      _ => textMuted,
    };

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Move a card. Moving to Blocked asks why first. Returns true when the card moved.
Future<bool> moveWithPrompt(BuildContext context, ApiClient api, String id, String status) async {
  String? reason;
  if (status == 'blocked') {
    reason = await _askReason(context);
    if (reason == null) return false;
  }
  try {
    await api.moveTask(id, status, blockedReason: reason);
    return true;
  } on ApiException catch (e) {
    if (context.mounted) _say(context, e.message);
    return false;
  }
}

Future<String?> _askReason(BuildContext context) {
  final text = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('What is stopping it?'.tr),
      content: TextField(
        controller: text,
        autofocus: true,
        maxLength: 500,
        decoration: InputDecoration(labelText: 'Reason'.tr),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text('Cancel'.tr)),
        FilledButton(
          onPressed: () {
            final t = text.text.trim();
            if (t.isNotEmpty) Navigator.pop(c, t);
          },
          child: Text('Mark blocked'.tr),
        ),
      ],
    ),
  );
}

/// My tasks, grouped by column, with a Team view for people who have reports.
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key, required this.session, required this.onSignOut});
  final Session session;
  final VoidCallback onSignOut;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<PersonLoad> _team = [];
  bool _showTeam = false;
  final _mine = GlobalKey<TaskBoardViewState>();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadTeam();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      _mine.currentState?.reload();
      _loadTeam();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadTeam() async {
    try {
      final rows = await widget.session.api.taskSummary();
      if (mounted) setState(() => _team = rows);
    } on ApiException catch (e) {
      if (e.status == 401) widget.onSignOut();
    }
  }

  Future<void> _newTask() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => NewTaskScreen(session: widget.session, team: _team)),
    );
    if (done == true) _mine.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final hasTeam = _team.isNotEmpty;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: BrandAppBar(
        title: _showTeam && hasTeam ? 'My team'.tr : 'My tasks'.tr,
        onMenu: context.dependOnInheritedWidgetOfExactType<AppScope>()?.menu,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: brandBrown,
        foregroundColor: Colors.white,
        onPressed: _newTask,
        icon: const Icon(Icons.add),
        label: Text('New task'.tr),
      ),
      body: Column(children: [
        if (hasTeam)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text('Mine'.tr)),
                ButtonSegment(value: true, label: Text('Team'.tr)),
              ],
              selected: {_showTeam},
              onSelectionChanged: (s) => setState(() => _showTeam = s.first),
            ),
          ),
        Expanded(
          child: IndexedStack(index: _showTeam && hasTeam ? 1 : 0, children: [
            TaskBoardView(key: _mine, session: widget.session, onSignOut: widget.onSignOut, mine: true),
            TeamView(session: widget.session, rows: _team, onRefresh: _loadTeam, onSignOut: widget.onSignOut),
          ]),
        ),
      ]),
    );
  }
}

/// The columns of one person's board. [mine] asks for my own id first.
class TaskBoardView extends StatefulWidget {
  const TaskBoardView({super.key, required this.session, required this.onSignOut, this.person, this.mine = false});
  final Session session;
  final VoidCallback onSignOut;
  final String? person; // another person's board (the team view)
  final bool mine;

  @override
  State<TaskBoardView> createState() => TaskBoardViewState();
}

class TaskBoardViewState extends State<TaskBoardView> {
  TaskBoard? _board;
  String? _error;
  String? _myId;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final api = widget.session.api;
      var person = widget.person;
      if (widget.mine) person = _myId ??= widget.session.userId ?? await api.myId();
      final board = await api.taskBoard(person: person);
      if (!mounted) return;
      setState(() {
        _board = board;
        _error = null;
      });
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSignOut();
        return;
      }
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _open(TaskCard c) async {
    if (c.isJob) {
      _say(context, 'This is a workshop job. Open it in Production on the workshop PC.'.tr);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TaskDetailScreen(session: widget.session, taskId: c.id, onSignOut: widget.onSignOut),
    ));
    reload();
  }

  Future<void> _move(TaskCard c, String status) async {
    if (await moveWithPrompt(context, widget.session.api, c.id, status)) reload();
  }

  @override
  Widget build(BuildContext context) {
    final board = _board;
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 90), children: [
        if (board == null && _error != null)
          Padding(padding: const EdgeInsets.all(12), child: Text(_error!))
        else if (board == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else if (board.isEmpty)
          WarmCard(child: Text('Nothing on the board. Tap "New task" to add one.'.tr))
        else
          for (final status in taskColumns)
            if (board.cardsIn(status).isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8, top: 4),
                child: Row(children: [
                  Flexible(child: Text(columnLabel(status), style: serif(20))),
                  const SizedBox(width: 8),
                  StatusChip('${board.cardsIn(status).length}', columnColor(status)),
                ]),
              ),
              for (final c in board.cardsIn(status)) ...[
                TaskCardTile(card: c, onOpen: _open, onMove: _move),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 8),
            ],
      ]),
    );
  }
}

class TaskCardTile extends StatelessWidget {
  const TaskCardTile({super.key, required this.card, required this.onOpen, required this.onMove});
  final TaskCard card;
  final void Function(TaskCard) onOpen;
  final void Function(TaskCard, String) onMove;

  @override
  Widget build(BuildContext context) {
    final next = card.isJob ? null : nextMove(card.status);
    final due = dayText(card.dueDate);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onOpen(card),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text(card.title, style: const TextStyle(fontWeight: FontWeight.w600))),
              if (card.isJob) ...[
                const SizedBox(width: 8),
                StatusChip('Workshop job'.tr, brandBrown),
              ] else if (card.priority == 'high' || card.priority == 'urgent') ...[
                const SizedBox(width: 8),
                StatusChip(priorityLabel(card.priority), priorityColor(card.priority)),
              ],
            ]),
            const SizedBox(height: 4),
            Text(
              [
                card.number,
                if (card.peopleText.isNotEmpty) card.peopleText,
                if (due.isNotEmpty) 'due {0}'.trf([due]),
              ].where((t) => t.isNotEmpty).join('  ·  '),
              style: TextStyle(fontSize: 12, color: card.overdue ? badRed : textMuted),
            ),
            if (card.overdue)
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Overdue'.tr, style: TextStyle(fontSize: 12, color: badRed, fontWeight: FontWeight.w600)),
              ),
            if (card.status == 'blocked' && card.blockedReason != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(card.blockedReason!, style: const TextStyle(fontSize: 13, color: badRed)),
              ),
            if (card.isJob)
              Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Change it in Production'.tr, style: TextStyle(fontSize: 12, color: textMuted)),
              )
            else
              Row(children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: next == null ? null : TextButton(onPressed: () => onMove(card, next.status), child: Text(next.label)),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Move to'.tr,
                  icon: const Icon(Icons.more_horiz, color: textMuted),
                  onSelected: (s) => onMove(card, s),
                  itemBuilder: (_) => [
                    for (final s in taskColumns)
                      if (s != card.status) PopupMenuItem(value: s, child: Text('Move to {0}'.trf([columnLabel(s)]))),
                  ],
                ),
              ]),
          ]),
        ),
      ),
    );
  }
}

/// How each person under me is getting on; tap one to see their board.
class TeamView extends StatelessWidget {
  const TeamView({super.key, required this.session, required this.rows, required this.onRefresh, required this.onSignOut});
  final Session session;
  final List<PersonLoad> rows;
  final Future<void> Function() onRefresh;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 90), children: [
          for (final (p, depth) in PersonLoad.inOrder(rows)) ...[
            Padding(
              padding: EdgeInsets.only(left: 18.0 * depth.clamp(0, 4)),
              child: Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => PersonBoardScreen(session: session, person: p, onSignOut: onSignOut),
                  )),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        if (p.overdue > 0) StatusChip('{0} overdue'.trf([p.overdue]), badRed),
                      ]),
                      Text(p.role, style: const TextStyle(fontSize: 12, color: textMuted)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 14, runSpacing: 4, children: [
                        for (final (label, n) in [
                          ('To do'.tr, p.todo),
                          ('In progress'.tr, p.inProgress),
                          ('Blocked'.tr, p.blocked),
                          ('In review'.tr, p.review),
                          ('Done this week'.tr, p.doneLast7Days),
                        ])
                          Text('$label $n',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: label == 'Blocked'.tr && n > 0 ? FontWeight.w700 : FontWeight.w400,
                                color: label == 'Blocked'.tr && n > 0 ? badRed : textBrown,
                              )),
                      ]),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ]),
      );
}

/// One person's board, opened from the team view.
class PersonBoardScreen extends StatelessWidget {
  const PersonBoardScreen({super.key, required this.session, required this.person, required this.onSignOut});
  final Session session;
  final PersonLoad person;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        appBar: BrandAppBar(title: person.name, subtitle: person.role, back: true),
        body: TaskBoardView(session: session, onSignOut: onSignOut, person: person.userId),
      );
}

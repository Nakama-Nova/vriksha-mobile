import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../tasks.dart';
import '../theme.dart';
import '../widgets.dart';
import 'notices_screen.dart';
import 'tasks_screen.dart';
import '../lang.dart';

/// One task: where it stands, one-tap moves, its history and comments.
class TaskDetailScreen extends StatefulWidget {
  const TaskDetailScreen({super.key, required this.session, required this.taskId, required this.onSignOut});
  final Session session;
  final String taskId;
  final VoidCallback onSignOut;

  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  TaskDetail? _task;
  String? _error;
  final _note = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final t = await widget.session.api.taskDetail(widget.taskId);
      if (!mounted) return;
      setState(() {
        _task = t;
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

  Future<void> _move(String status) async {
    if (await moveWithPrompt(context, widget.session.api, widget.taskId, status)) _load();
  }

  Future<void> _send() async {
    final text = _note.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.session.api.commentOnTask(widget.taskId, text);
      _note.clear();
      await _load();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _task;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: BrandAppBar(title: t?.number.isNotEmpty == true ? t!.number : 'Task'.tr, back: true),
      body: t == null
          ? Center(
              child: _error != null
                  ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!))
                  : const CircularProgressIndicator())
          : Column(children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(20), children: _body(t)),
                ),
              ),
              ActionBar(
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _note,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(hintText: 'Write a comment'.tr),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                    tooltip: 'Send comment'.tr,
                  ),
                ]),
              ),
            ]),
    );
  }

  List<Widget> _body(TaskDetail t) {
    final next = nextMove(t.status);
    final due = dayText(t.dueDate);
    final closed = t.status == 'cancelled';
    return [
      Text(t.title, style: serif(24)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 6, children: [
        StatusChip(columnLabel(t.status), columnColor(t.status), fill: true),
        StatusChip(priorityLabel(t.priority), priorityColor(t.priority)),
        if (t.overdue) StatusChip('Overdue'.tr, badRed),
      ]),
      const SizedBox(height: 12),
      Text(
        [
          t.assigneeName == null ? 'Not given to anyone yet'.tr : 'With {0}'.trf([t.assigneeName]),
          if (due.isNotEmpty) 'due {0}'.trf([due]),
        ].join('  ·  '),
        style: const TextStyle(fontSize: 13, color: textMuted),
      ),
      if (t.status == 'blocked' && t.blockedReason != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Blocked: {0}'.trf([t.blockedReason]), style: const TextStyle(color: badRed)),
        ),
      if (t.description != null && t.description!.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 12), child: Text(t.description!)),
      const SizedBox(height: 16),
      if (closed)
        WarmCard(child: Text('This task was cancelled.'.tr))
      else
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (next != null) FilledButton(onPressed: () => _move(next.status), child: Text(next.label)),
          for (final s in taskColumns)
            if (s != t.status && s != next?.status)
              OutlinedButton(onPressed: () => _move(s), child: Text(columnLabel(s))),
        ]),
      const SizedBox(height: 22),
      Text('History'.tr, style: serif(20)),
      const SizedBox(height: 6),
      if (t.history.isEmpty) Text('Nothing yet.'.tr, style: TextStyle(color: textMuted)),
      for (final e in t.history.reversed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: Icon(e.isComment ? Icons.chat_bubble_outline : Icons.history, color: brandGold, size: 20),
          title: e.isComment
              ? Text('${e.actorName ?? 'Someone'.tr}: ${e.text}', style: const TextStyle(fontSize: 14))
              : Text(e.text, style: const TextStyle(fontSize: 14)),
          subtitle: Text(NoticesScreen.when(e.createdAt), style: const TextStyle(fontSize: 12)),
        ),
    ];
  }
}

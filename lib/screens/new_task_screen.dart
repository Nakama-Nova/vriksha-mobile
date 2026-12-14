import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../tasks.dart';
import '../theme.dart';
import '../widgets.dart';
import '../lang.dart';

/// Add a task: for me, for someone under me, or for nobody yet (the backlog).
class NewTaskScreen extends StatefulWidget {
  const NewTaskScreen({super.key, required this.session, required this.team});
  final Session session;
  final List<PersonLoad> team; // who I may give work to besides myself

  @override
  State<NewTaskScreen> createState() => _NewTaskScreenState();
}

class _NewTaskScreenState extends State<NewTaskScreen> {
  static const _me = 'me';
  static const _backlog = 'backlog';

  final _title = TextEditingController();
  final _description = TextEditingController();
  String _who = _me;
  String _priority = 'normal';
  DateTime? _due;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _due ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2),
    );
    if (d != null) setState(() => _due = d);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Give the task a title'.tr);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final due = _due;
      await widget.session.api.createTask(
        title: title,
        description: _description.text.trim(),
        assigneeId: _who == _me || _who == _backlog ? null : _who,
        backlog: _who == _backlog,
        priority: _priority,
        dueDate: due == null
            ? null
            : '${due.year}-${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')}',
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final due = _due;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: BrandAppBar(title: 'New task'.tr, back: true),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        TextField(controller: _title, maxLength: 200, decoration: InputDecoration(labelText: 'Title'.tr)),
        const SizedBox(height: 8),
        TextField(
          controller: _description,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(labelText: 'Details (optional)'.tr),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(isExpanded: true, 
          initialValue: _who,
          decoration: InputDecoration(labelText: 'Give it to'.tr),
          items: [
            DropdownMenuItem(value: _me, child: Text('Me'.tr)),
            for (final p in widget.team) DropdownMenuItem(value: p.userId, child: Text(p.name)),
            DropdownMenuItem(value: _backlog, child: Text('Nobody yet (backlog)'.tr)),
          ],
          onChanged: (v) => setState(() => _who = v ?? _me),
        ),
        const SizedBox(height: 16),
        Text('Priority'.tr, style: TextStyle(color: textMuted, fontSize: 13)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            for (final p in ['low', 'normal', 'high', 'urgent']) ButtonSegment(value: p, label: Text(priorityLabel(p))),
          ],
          selected: {_priority},
          onSelectionChanged: (s) => setState(() => _priority = s.first),
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 4, runSpacing: 4, children: [
          OutlinedButton.icon(
            onPressed: _pickDue,
            icon: const Icon(Icons.event_outlined),
            label: Text(due == null ? 'Due date (optional)'.tr : 'Due {0}'.trf([dayText(due.toIso8601String())])),
          ),
          if (due != null) TextButton(onPressed: () => setState(() => _due = null), child: Text('Clear'.tr)),
        ]),
        if (_error != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: badRed))),
      ]),
      bottomNavigationBar: ActionBar(
        child: FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…'.tr : 'Add task'.tr)),
      ),
    );
  }
}

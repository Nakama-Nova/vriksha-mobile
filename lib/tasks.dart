import 'lang.dart';
// The staff task board: what the server sends (docs/TASKS.md in the backend) and the
// plain words the phone shows for it.

/// The board's columns, left to right. `cancelled` takes a card off the board, so it is
/// not a column here.
const taskColumns = ['todo', 'in_progress', 'blocked', 'review', 'done'];

String columnLabel(String status) => switch (status) {
      'todo' => 'To do'.tr,
      'in_progress' => 'In progress'.tr,
      'blocked' => 'Blocked'.tr,
      'review' => 'In review'.tr,
      'done' => 'Done'.tr,
      'cancelled' => 'Cancelled'.tr,
      _ => status,
    };

String priorityLabel(String p) => switch (p) {
      'low' => 'Low'.tr,
      'high' => 'High'.tr,
      'urgent' => 'Urgent'.tr,
      _ => 'Normal'.tr,
    };

/// The one tap that usually comes next, or null when there is none.
({String status, String label})? nextMove(String status) => switch (status) {
      'todo' => (status: 'in_progress', label: 'Start'.tr),
      'in_progress' => (status: 'review', label: 'Send for review'.tr),
      'blocked' => (status: 'in_progress', label: 'Unblock'.tr),
      'review' => (status: 'done', label: 'Done'.tr),
      _ => null,
    };

/// "27 Oct" for a `2026-10-27` date, or '' when there is none.
String dayText(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  if (d == null) return '';
  final months = ['Jan'.tr, 'Feb'.tr, 'Mar'.tr, 'Apr'.tr, 'May'.tr, 'Jun'.tr, 'Jul'.tr, 'Aug'.tr, 'Sep'.tr, 'Oct'.tr, 'Nov'.tr, 'Dec'.tr];
  return '${d.day} ${months[d.month - 1]}';
}

class PersonRef {
  PersonRef(this.id, this.name);
  final String id;
  final String name;

  factory PersonRef.fromJson(Map<String, dynamic> j) => PersonRef(j['id'] as String, j['name'] as String);
}

/// One card on the board. A `job` card mirrors a workshop job: it cannot be moved here.
class TaskCard {
  TaskCard({
    required this.id,
    required this.kind,
    required this.number,
    required this.title,
    required this.status,
    required this.priority,
    required this.people,
    required this.overdue,
    this.dueDate,
    this.blockedReason,
  });

  final String id;
  final String kind;
  final String number;
  final String title;
  final String status;
  final String priority;
  final List<PersonRef> people;
  final bool overdue;
  final String? dueDate;
  final String? blockedReason;

  bool get isJob => kind == 'job';

  String get peopleText => people.map((p) => p.name).join(', ');

  factory TaskCard.fromJson(Map<String, dynamic> j) => TaskCard(
        id: j['id'] as String,
        kind: (j['kind'] as String?) ?? 'task',
        number: (j['number'] as String?) ?? '',
        title: j['title'] as String,
        status: j['status'] as String,
        priority: (j['priority'] as String?) ?? 'normal',
        people: ((j['people'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(PersonRef.fromJson)
            .toList(),
        overdue: (j['overdue'] as bool?) ?? false,
        dueDate: j['due_date'] as String?,
        blockedReason: j['blocked_reason'] as String?,
      );
}

class TaskBoard {
  TaskBoard(this.columns);
  final Map<String, List<TaskCard>> columns;

  List<TaskCard> cardsIn(String status) => columns[status] ?? const [];

  bool get isEmpty => columns.values.every((c) => c.isEmpty);

  factory TaskBoard.fromJson(Map<String, dynamic> j) => TaskBoard({
        for (final c in (j['columns'] as List).cast<Map<String, dynamic>>())
          c['status'] as String:
              (c['cards'] as List).cast<Map<String, dynamic>>().map(TaskCard.fromJson).toList(),
      });
}

/// One line of a task's history.
class TaskEvent {
  TaskEvent({required this.kind, required this.createdAt, this.actorName, this.fromStatus, this.toStatus, this.note});

  final String kind; // created, assigned, status, edited, comment
  final String createdAt;
  final String? actorName;
  final String? fromStatus;
  final String? toStatus;
  final String? note;

  bool get isComment => kind == 'comment';

  /// What happened, in plain words ("Asha moved it to In review").
  String get text {
    final who = actorName ?? 'Someone'.tr;
    return switch (kind) {
      'created' => '{0} made this task'.trf([who]),
      'assigned' => '{0} gave it to someone{1}'.trf([who, note == null ? '' : ': $note']),
      'status' => '{0} moved it to {1}{2}'.trf([who, columnLabel(toStatus ?? ''), note == null ? '' : ': $note']),
      'edited' => '{0} changed it{1}'.trf([who, note == null ? '' : ': $note']),
      _ => note ?? '',
    };
  }

  factory TaskEvent.fromJson(Map<String, dynamic> j) => TaskEvent(
        kind: j['kind'] as String,
        createdAt: j['created_at'] as String,
        actorName: j['actor_name'] as String?,
        fromStatus: j['from_status'] as String?,
        toStatus: j['to_status'] as String?,
        note: j['note'] as String?,
      );
}

class TaskDetail {
  TaskDetail({
    required this.id,
    required this.number,
    required this.title,
    required this.status,
    required this.priority,
    required this.overdue,
    required this.canEdit,
    required this.history,
    this.description,
    this.assigneeName,
    this.dueDate,
    this.blockedReason,
  });

  final String id;
  final String number;
  final String title;
  final String status;
  final String priority;
  final bool overdue;
  final bool canEdit;
  final List<TaskEvent> history;
  final String? description;
  final String? assigneeName;
  final String? dueDate;
  final String? blockedReason;

  factory TaskDetail.fromJson(Map<String, dynamic> j) => TaskDetail(
        id: j['id'] as String,
        number: (j['number'] as String?) ?? '',
        title: j['title'] as String,
        status: j['status'] as String,
        priority: (j['priority'] as String?) ?? 'normal',
        overdue: (j['overdue'] as bool?) ?? false,
        canEdit: (j['can_edit'] as bool?) ?? false,
        description: j['description'] as String?,
        assigneeName: j['assignee_name'] as String?,
        dueDate: j['due_date'] as String?,
        blockedReason: j['blocked_reason'] as String?,
        history: ((j['history'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(TaskEvent.fromJson)
            .toList(),
      );
}

/// How one person under me is getting on (the team view).
class PersonLoad {
  PersonLoad({
    required this.userId,
    required this.name,
    required this.role,
    this.reportsToId,
    this.todo = 0,
    this.inProgress = 0,
    this.blocked = 0,
    this.review = 0,
    this.overdue = 0,
    this.doneLast7Days = 0,
  });

  final String userId;
  final String name;
  final String role;
  final String? reportsToId;
  final int todo;
  final int inProgress;
  final int blocked;
  final int review;
  final int overdue;
  final int doneLast7Days;

  factory PersonLoad.fromJson(Map<String, dynamic> j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return PersonLoad(
      userId: j['user_id'] as String,
      name: j['name'] as String,
      role: (j['role'] as String?) ?? '',
      reportsToId: j['reports_to_id'] as String?,
      todo: n('todo'),
      inProgress: n('in_progress'),
      blocked: n('blocked'),
      review: n('review'),
      overdue: n('overdue'),
      doneLast7Days: n('done_last_7_days'),
    );
  }

  /// The summary in the order of the hierarchy (a person, then those under them), with
  /// how deep each one is. People whose manager is not in the list start at depth 0.
  static List<(PersonLoad, int)> inOrder(List<PersonLoad> rows) {
    final ids = rows.map((r) => r.userId).toSet();
    final out = <(PersonLoad, int)>[];
    final seen = <String>{};
    void walk(PersonLoad p, int depth) {
      if (!seen.add(p.userId)) return;
      out.add((p, depth));
      for (final r in rows.where((r) => r.reportsToId == p.userId)) {
        walk(r, depth + 1);
      }
    }

    for (final r in rows.where((r) => r.reportsToId == null || !ids.contains(r.reportsToId))) {
      walk(r, 0);
    }
    return out;
  }
}

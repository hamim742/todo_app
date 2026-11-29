class Task {
  Task({
    required this.id,
    required this.title,
    required this.dueAt,
    required this.remindBefore,
    required this.priority,
    required this.completed,
    this.repeat = 'none',
    this.description,
    this.goalId,
  });

  final String id;
  final String title;
  final String? description;
  final DateTime dueAt; // local time
  final int remindBefore; // minutes
  final String priority; // low | medium | high
  final String repeat; // none | daily | weekly | monthly
  final bool completed;
  final String? goalId;

  /// "Missed" is derived: not completed and the time has already passed.
  bool get isMissed => !completed && dueAt.isBefore(DateTime.now());
  DateTime get ringAt => dueAt.subtract(Duration(minutes: remindBefore));

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        description: j['description'] as String?,
        dueAt: DateTime.parse(j['dueAt'] as String).toLocal(),
        remindBefore: (j['remindBefore'] as num?)?.toInt() ?? 0,
        priority: j['priority'] as String? ?? 'medium',
        completed: j['status'] == 'completed',
        repeat: j['repeat'] as String? ?? 'none',
        goalId: j['goalId'] as String?,
      );
}

class Goal {
  Goal({
    required this.id,
    required this.title,
    required this.total,
    required this.completed,
    required this.missed,
    required this.pending,
    required this.progress,
    this.targetDate,
  });

  final String id;
  final String title;
  final DateTime? targetDate;
  final int total, completed, missed, pending, progress;

  factory Goal.fromJson(Map<String, dynamic> j) {
    final s = j['stats'] as Map<String, dynamic>;
    return Goal(
      id: j['id'] as String,
      title: j['title'] as String,
      targetDate: j['targetDate'] == null
          ? null
          : DateTime.parse(j['targetDate'] as String).toLocal(),
      total: s['total'] as int,
      completed: s['completed'] as int,
      missed: s['missed'] as int,
      pending: s['pending'] as int,
      progress: s['progress'] as int,
    );
  }
}

class User {
  User({required this.id, required this.name, required this.email});
  final String id, name, email;
  factory User.fromJson(Map<String, dynamic> j) =>
      User(id: j['id'] as String, name: j['name'] as String, email: j['email'] as String);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'email': email};
}

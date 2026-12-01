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
    this.snoozedUntil,
    this.completedAt,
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

  /// Alarm snoozed: it rings again at this time. The deadline ([dueAt]) never moves.
  final DateTime? snoozedUntil; // local time

  /// When the task was ticked off (null while pending, or if the server did not say).
  final DateTime? completedAt; // local time

  Task copyWith({
    bool? completed,
    DateTime? snoozedUntil,
    bool clearSnooze = false,
    DateTime? completedAt,
    bool clearCompletedAt = false,
  }) =>
      Task(
        id: id,
        title: title,
        description: description,
        dueAt: dueAt,
        remindBefore: remindBefore,
        priority: priority,
        completed: completed ?? this.completed,
        repeat: repeat,
        goalId: goalId,
        snoozedUntil: clearSnooze ? null : (snoozedUntil ?? this.snoozedUntil),
        completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      );

  /// "Missed" is derived: not completed and the time has already passed.
  bool get isMissed => !completed && dueAt.isBefore(DateTime.now());
  /// When the alarm rings: the snooze time while a snooze is pending, otherwise `dueAt - remindBefore`.
  DateTime get ringAt => ringAtFor(DateTime.now());
  DateTime ringAtFor(DateTime now) {
    final s = snoozedUntil;
    if (s != null && s.isAfter(now)) return s;
    return dueAt.subtract(Duration(minutes: remindBefore));
  }

  bool isSnoozed(DateTime now) => !completed && snoozedUntil != null && snoozedUntil!.isAfter(now);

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
        snoozedUntil: j['snoozedUntil'] == null ? null : DateTime.parse(j['snoozedUntil'] as String).toLocal(),
        completedAt: j['completedAt'] == null ? null : DateTime.parse(j['completedAt'] as String).toLocal(),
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

  /// [clearTarget] removes the target date (a plain `targetDate: null` means "keep it").
  Goal copyWith({String? title, DateTime? targetDate, bool clearTarget = false}) => Goal(
        id: id,
        title: title ?? this.title,
        targetDate: clearTarget ? null : (targetDate ?? this.targetDate),
        total: total,
        completed: completed,
        missed: missed,
        pending: pending,
        progress: progress,
      );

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

/// The signed-in identity. A guest is a device-only account created silently by the server.
class SessionUser {
  const SessionUser({required this.id, required this.name, required this.email, this.picture, String? provider, this.hasGoogle = false})
      : rawProvider = provider;
  final String id, name, email;
  final String? picture;

  /// The account has used Google sign-in at some point (it may ALSO have a password).
  final bool hasGoogle;

  /// What the server said: 'guest' | 'password' | 'google'. Null for sessions saved before the server sent it.
  final String? rawProvider;

  static const guestSuffix = '@guest.local';
  bool get isGuest => isGuestEmail(email);

  /// How this account signs in. Without a server value: guest by e-mail, otherwise assume e-mail + password.
  String get provider => rawProvider ?? (isGuest ? 'guest' : 'password');
  bool get providerKnown => rawProvider != null;
  bool get isGoogle => provider == 'google';

  SessionUser copyWith({String? name}) =>
      SessionUser(id: id, name: name ?? this.name, email: email, picture: picture, provider: rawProvider, hasGoogle: hasGoogle);

  factory SessionUser.fromJson(Map<String, dynamic> j) => SessionUser(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        email: j['email'] as String? ?? '',
        picture: j['picture'] as String?,
        provider: (j['provider'] is String && (j['provider'] as String).isNotEmpty) ? j['provider'] as String : null,
        hasGoogle: j['hasGoogle'] == true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'picture': picture,
        if (rawProvider != null) 'provider': rawProvider,
        'hasGoogle': hasGoogle,
      };
}

bool isGuestEmail(String email) => email.toLowerCase().endsWith(SessionUser.guestSuffix);

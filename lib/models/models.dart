class Task {
  Task({
    required this.id,
    required this.title,
    required this.dueAt,
    required this.remindBefore,
    this.remindAfter = 0,
    required this.priority,
    required this.completed,
    this.repeat = 'none',
    this.repeatDays = const [],
    this.repeatMonthDay,
    this.description,
    this.goalId,
    this.snoozedUntil,
    this.completedAt,
    this.anchor,
  });

  final String id;
  final String title;
  final String? description;
  final DateTime dueAt; // local time
  final int remindBefore; // minutes

  /// Rings again this many minutes after [dueAt] if the task is still pending ("have you started?"); 0 = off.
  final int remindAfter;
  final String priority; // low | medium | high
  final String repeat; // none | daily | weekly | monthly | yearly | weekdays

  /// For repeat 'weekdays': the days it rings, as UTC weekdays 0 (Sun) … 6 (Sat) — see utils/repeat.dart.
  final List<int> repeatDays;

  /// For repeat 'monthly' / 'yearly': the series' day of the month (set by the server), so a 31st bill goes
  /// Jan 31 → Feb 28 → Mar 31 instead of sticking to the 28th. Null for older tasks: the date's own day is used.
  final int? repeatMonthDay;
  final bool completed;
  final String? goalId;

  /// Alarm snoozed: it rings again at this time. The deadline ([dueAt]) never moves.
  final DateTime? snoozedUntil; // local time

  /// When the task was ticked off (null while pending, or if the server did not say).
  final DateTime? completedAt; // local time

  /// Tied to a prayer instead of a clock time: "asr:after" etc. (utils/prayer_anchor.dart). [dueAt] is the moment.
  final String? anchor;

  /// The same shape the server sends, so a cached task parses back with [Task.fromJson].
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'dueAt': dueAt.toUtc().toIso8601String(),
    'remindBefore': remindBefore,
    'remindAfter': remindAfter,
    'priority': priority,
    'status': completed ? 'completed' : 'pending',
    'repeat': repeat,
    if (repeatDays.isNotEmpty) 'repeatDays': repeatDays,
    if (repeatMonthDay != null) 'repeatMonthDay': repeatMonthDay,
    'goalId': goalId,
    'snoozedUntil': snoozedUntil?.toUtc().toIso8601String(),
    'completedAt': completedAt?.toUtc().toIso8601String(),
    if (anchor != null) 'anchor': anchor,
  };

  Task copyWith({
    String? id,
    String? title,
    String? description,
    bool clearDescription = false,
    DateTime? dueAt,
    int? remindBefore,
    int? remindAfter,
    String? priority,
    String? repeat,
    List<int>? repeatDays,
    int? repeatMonthDay,
    String? goalId,
    bool clearGoal = false,
    bool? completed,
    DateTime? snoozedUntil,
    bool clearSnooze = false,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    String? anchor,
    bool clearAnchor = false,
  }) => Task(
    id: id ?? this.id,
    title: title ?? this.title,
    description: clearDescription ? null : (description ?? this.description),
    dueAt: dueAt ?? this.dueAt,
    remindBefore: remindBefore ?? this.remindBefore,
    remindAfter: remindAfter ?? this.remindAfter,
    priority: priority ?? this.priority,
    completed: completed ?? this.completed,
    repeat: repeat ?? this.repeat,
    repeatDays: repeatDays ?? this.repeatDays,
    repeatMonthDay: repeatMonthDay ?? this.repeatMonthDay,
    goalId: clearGoal ? null : (goalId ?? this.goalId),
    snoozedUntil: clearSnooze ? null : (snoozedUntil ?? this.snoozedUntil),
    completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
    anchor: clearAnchor ? null : (anchor ?? this.anchor),
  );

  /// "Missed" is derived: not completed and the time has already passed.
  /// A task snoozed into the future is not missed yet (it rings again at the snooze time).
  bool get isMissed {
    final now = DateTime.now();
    return !completed && dueAt.isBefore(now) && !isSnoozed(now);
  }

  /// When the alarm rings: the snooze time while a snooze is pending, otherwise `dueAt - remindBefore`.
  DateTime get ringAt => ringAtFor(DateTime.now());
  DateTime ringAtFor(DateTime now) {
    final s = snoozedUntil;
    if (s != null && s.isAfter(now)) return s;
    return dueAt.subtract(Duration(minutes: remindBefore));
  }

  bool isSnoozed(DateTime now) =>
      !completed && snoozedUntil != null && snoozedUntil!.isAfter(now);

  factory Task.fromJson(Map<String, dynamic> j) => Task(
    id: j['id'] as String,
    title: j['title'] as String,
    description: j['description'] as String?,
    dueAt: DateTime.parse(j['dueAt'] as String).toLocal(),
    remindBefore: (j['remindBefore'] as num?)?.toInt() ?? 0,
    remindAfter: ((j['remindAfter'] as num?)?.toInt() ?? 0).clamp(0, 1440),
    priority: j['priority'] as String? ?? 'medium',
    completed: j['status'] == 'completed',
    repeat: j['repeat'] as String? ?? 'none',
    repeatDays: [
      for (final d in (j['repeatDays'] as List? ?? const []))
        if (d is num) d.toInt(),
    ],
    repeatMonthDay: (j['repeatMonthDay'] as num?)?.toInt(),
    goalId: j['goalId'] as String?,
    snoozedUntil: j['snoozedUntil'] == null
        ? null
        : DateTime.parse(j['snoozedUntil'] as String).toLocal(),
    completedAt: j['completedAt'] == null
        ? null
        : DateTime.parse(j['completedAt'] as String).toLocal(),
    anchor: j['anchor'] as String?,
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
  Goal copyWith({
    String? id,
    String? title,
    DateTime? targetDate,
    bool clearTarget = false,
  }) => Goal(
    id: id ?? this.id,
    title: title ?? this.title,
    targetDate: clearTarget ? null : (targetDate ?? this.targetDate),
    total: total,
    completed: completed,
    missed: missed,
    pending: pending,
    progress: progress,
  );

  /// This goal with its numbers re-counted from [tasks] (used offline, where the server can't do it).
  Goal withStatsFrom(Iterable<Task> tasks, DateTime now) {
    var t = 0, c = 0, m = 0;
    for (final x in tasks) {
      if (x.goalId != id) continue;
      t++;
      if (x.completed) {
        c++;
      } else if (x.dueAt.isBefore(now)) {
        m++;
      }
    }
    return Goal(
      id: id,
      title: title,
      targetDate: targetDate,
      total: t,
      completed: c,
      missed: m,
      pending: t - c - m,
      progress: t == 0 ? 0 : (c / t * 100).round(),
    );
  }

  /// The same shape the server sends, so a cached goal parses back with [Goal.fromJson].
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'targetDate': targetDate?.toUtc().toIso8601String(),
    'stats': {
      'total': total,
      'completed': completed,
      'missed': missed,
      'pending': pending,
      'progress': progress,
    },
  };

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
  const SessionUser({
    required this.id,
    required this.name,
    required this.email,
    this.picture,
    String? provider,
    this.hasGoogle = false,
    this.isVerified,
  }) : rawProvider = provider;
  final String id, name, email;
  final String? picture;

  /// The account has used Google sign-in at some point (it may ALSO have a password).
  final bool hasGoogle;

  /// Whether the e-mail address has been confirmed. Null when the server (or an older saved session) didn't say.
  final bool? isVerified;

  /// What the server said: 'guest' | 'password' | 'google'. Null for sessions saved before the server sent it.
  final String? rawProvider;

  static const guestSuffix = '@guest.local';
  bool get isGuest => isGuestEmail(email);

  /// How this account signs in. Without a server value: guest by e-mail, otherwise assume e-mail + password.
  String get provider => rawProvider ?? (isGuest ? 'guest' : 'password');
  bool get providerKnown => rawProvider != null;
  bool get isGoogle => provider == 'google';

  /// An e-mail + password account whose address is known to be unconfirmed (unknown → no nagging).
  bool get needsEmailVerification =>
      isVerified == false && provider == 'password' && !isGuest;

  SessionUser copyWith({String? name}) => SessionUser(
    id: id,
    name: name ?? this.name,
    email: email,
    picture: picture,
    provider: rawProvider,
    hasGoogle: hasGoogle,
    isVerified: isVerified,
  );

  factory SessionUser.fromJson(Map<String, dynamic> j) => SessionUser(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    email: j['email'] as String? ?? '',
    picture: j['picture'] as String?,
    provider: (j['provider'] is String && (j['provider'] as String).isNotEmpty)
        ? j['provider'] as String
        : null,
    hasGoogle: j['hasGoogle'] == true,
    isVerified: j['isVerified'] is bool ? j['isVerified'] as bool : null,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'picture': picture,
    if (rawProvider != null) 'provider': rawProvider,
    'hasGoogle': hasGoogle,
    if (isVerified != null) 'isVerified': isVerified,
  };
}

bool isGuestEmail(String email) =>
    email.toLowerCase().endsWith(SessionUser.guestSuffix);

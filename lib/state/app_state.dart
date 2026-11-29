import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../services/notification_service.dart';
import '../utils/dates.dart';

enum StartStatus { starting, ready, failed }

class AppState extends ChangeNotifier {
  final api = ApiClient();
  SharedPreferences? _p;

  StartStatus status = StartStatus.starting;
  String? startError;

  /// Global spinner: only initial load and pull-to-refresh.
  bool loading = false;
  bool firstLoadDone = false;
  String? error;

  List<Task> tasks = [];
  List<Goal> goals = [];

  /// Tasks with a request in flight — only their check button shows a spinner.
  final Set<String> busyIds = {};

  final Map<String, Timer> _pendingDeletes = {};
  Timer? _ticker;
  DateTime _lastTick = DateTime.now();

  // ------------------------------------------------------------------ views
  List<Task> _on(int offset) {
    final now = DateTime.now();
    return tasks.where((t) => dayDiff(t.dueAt, now) == offset).toList()..sort((a, b) => a.dueAt.compareTo(b.dueAt));
  }

  List<Task> get today => _on(0);
  List<Task> get tomorrow => _on(1);
  List<Task> get upcoming =>
      tasks.where((t) => !t.completed && !t.isMissed).toList()..sort((a, b) => a.dueAt.compareTo(b.dueAt));
  List<Task> get missed => tasks.where((t) => t.isMissed).toList()..sort((a, b) => b.dueAt.compareTo(a.dueAt));
  List<Task> get completed => tasks.where((t) => t.completed).toList()..sort((a, b) => b.dueAt.compareTo(a.dueAt));

  // ------------------------------------------------------------------ start / auth
  Future<void> start() async {
    status = StartStatus.starting;
    startError = null;
    notifyListeners();

    _p ??= await SharedPreferences.getInstance();
    api.reauth = _guestLogin;
    api.token = _p!.getString('token');

    if (api.token == null) {
      try {
        await _guestLogin();
      } on ApiException catch (e) {
        startError = e.message;
        status = StartStatus.failed;
        notifyListeners();
        return;
      }
    }

    status = StartStatus.ready;
    _ticker ??= Timer.periodic(const Duration(seconds: 20), (_) => _tick());
    notifyListeners();
    await refresh();
    _askNotificationPermissionOnce();
  }

  Future<bool>? _guestInFlight;
  Future<bool> _guestLogin() => _guestInFlight ??= _doGuestLogin().whenComplete(() => _guestInFlight = null);

  static String _randomHex(int bytes) {
    final r = Random.secure();
    return List.generate(bytes, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<bool> _doGuestLogin() async {
    final p = _p!;
    var id = p.getString('deviceId');
    var secret = p.getString('deviceSecret');
    if (id == null || secret == null) {
      id = _randomHex(16);
      secret = _randomHex(24);
      await p.setString('deviceId', id);
      await p.setString('deviceSecret', secret);
    }
    final data = await api.post('/auth/guest', body: {'deviceId': id, 'secret': secret}, retryOn401: false)
        as Map<String, dynamic>;
    api.token = data['accessToken'] as String;
    await p.setString('token', api.token!);
    return true;
  }

  Future<void> _askNotificationPermissionOnce() async {
    final p = _p!;
    if (p.getBool('notifAsked') ?? false) return;
    await p.setBool('notifAsked', true);
    await NotificationService.instance.requestPermissions();
    _scheduleSync();
  }

  // ------------------------------------------------------------------ loading
  Future<void> refresh({bool silent = false}) async {
    if (!silent) {
      loading = true;
      error = null;
      notifyListeners();
    }
    try {
      final res = await Future.wait([api.get('/tasks'), api.get('/goals')]);
      final fresh = (res[0] as List).map((e) => Task.fromJson(e as Map<String, dynamic>)).toList();
      // Don't let a stale server snapshot undo optimistic edits or resurrect pending deletes.
      final local = {for (final t in tasks) t.id: t};
      tasks = [
        for (final t in fresh)
          if (!_pendingDeletes.containsKey(t.id)) (busyIds.contains(t.id) ? (local[t.id] ?? t) : t),
      ];
      goals = (res[1] as List).map((e) => Goal.fromJson(e as Map<String, dynamic>)).toList();
      firstLoadDone = true;
      error = null;
      _scheduleSync();
    } on ApiException catch (e) {
      if (!silent) error = e.message;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> _refreshGoals() async {
    try {
      final g = await api.get('/goals') as List;
      goals = g.map((e) => Goal.fromJson(e as Map<String, dynamic>)).toList();
      notifyListeners();
    } on ApiException {
      // non-critical
    }
  }

  void _tick() {
    final now = DateTime.now();
    final crossed = tasks.any((t) => !t.completed && t.dueAt.isAfter(_lastTick) && !t.dueAt.isAfter(now));
    final newDay = dateOnly(now) != dateOnly(_lastTick);
    _lastTick = now;
    if (crossed || newDay) notifyListeners(); // task just became "missed" / day rolled over
  }

  // ------------------------------------------------------------------ alarms (serialised, coalesced)
  bool _syncQueued = false, _syncRunning = false;
  void _scheduleSync() {
    _syncQueued = true;
    if (!_syncRunning) _runSync();
  }

  Future<void> _runSync() async {
    _syncRunning = true;
    while (_syncQueued) {
      _syncQueued = false;
      try {
        await NotificationService.instance.syncReminders(List.of(tasks));
      } catch (_) {}
    }
    _syncRunning = false;
  }

  // ------------------------------------------------------------------ task actions
  void _replace(Task t) {
    final i = tasks.indexWhere((x) => x.id == t.id);
    if (i >= 0) tasks[i] = t;
  }

  /// Optimistic complete/reopen. Returns an error message (and rolls back) on failure.
  Future<String?> toggleDone(Task t) async {
    if (busyIds.contains(t.id)) return null;
    final done = !t.completed;
    if (done && isFutureDay(t.dueAt, DateTime.now())) return completeOnLabel(t.dueAt);
    final i = tasks.indexWhere((x) => x.id == t.id);
    if (i < 0) return null;
    final original = tasks[i];

    busyIds.add(t.id);
    tasks[i] = original.copyWith(completed: done);
    notifyListeners();
    _scheduleSync();
    try {
      final data = await api.patch('/tasks/${t.id}/${done ? 'complete' : 'reopen'}');
      final updated = Task.fromJson(data as Map<String, dynamic>);
      _replace(updated);
      if (done && updated.repeat != 'none') unawaited(refresh(silent: true)); // server created the next occurrence
      if (updated.goalId != null) unawaited(_refreshGoals());
      return null;
    } on ApiException catch (e) {
      _replace(original);
      return e.message;
    } finally {
      busyIds.remove(t.id);
      notifyListeners();
      _scheduleSync();
    }
  }

  Future<String?> addTask({
    required String title,
    String? description,
    required DateTime dueAt,
    int remindBefore = 0,
    String priority = 'medium',
    String repeat = 'none',
    String? goalId,
  }) async {
    try {
      final data = await api.post('/tasks', body: {
        'title': title,
        if (description != null && description.isNotEmpty) 'description': description,
        'dueAt': dueAt.toUtc().toIso8601String(),
        'remindBefore': remindBefore,
        'priority': priority,
        'repeat': repeat,
        'goalId': goalId,
      });
      tasks.add(Task.fromJson(data as Map<String, dynamic>));
      notifyListeners();
      _scheduleSync();
      unawaited(refresh(silent: true));
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<String?> updateTask(
    Task t, {
    required String title,
    String? description,
    required DateTime dueAt,
    required int remindBefore,
    required String priority,
    required String repeat,
    String? goalId,
  }) async {
    try {
      final data = await api.patch('/tasks/${t.id}', body: {
        'title': title,
        'description': (description == null || description.isEmpty) ? null : description,
        'dueAt': dueAt.toUtc().toIso8601String(),
        'remindBefore': remindBefore,
        'priority': priority,
        'repeat': repeat,
        'goalId': goalId,
      });
      _replace(Task.fromJson(data as Map<String, dynamic>));
      notifyListeners();
      _scheduleSync();
      if (repeat != 'none') unawaited(refresh(silent: true));
      if (goalId != t.goalId) unawaited(_refreshGoals());
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Removes the task from the UI at once and only really deletes it after [undoWindow],
  /// so an Undo is a plain local restore (no re-create, same id, same alarm).
  static const undoWindow = Duration(seconds: 4);

  void deleteWithUndo(Task t, {void Function(String message)? onError}) {
    tasks.removeWhere((x) => x.id == t.id);
    notifyListeners();
    _scheduleSync();
    _pendingDeletes[t.id] = Timer(undoWindow, () async {
      try {
        await api.delete('/tasks/${t.id}');
        _pendingDeletes.remove(t.id);
        if (t.goalId != null) unawaited(_refreshGoals());
      } on ApiException catch (e) {
        _pendingDeletes.remove(t.id);
        tasks.add(t);
        notifyListeners();
        _scheduleSync();
        onError?.call("Couldn't delete \"${t.title}\": ${e.message}");
      }
    });
  }

  void undoDelete(Task t) {
    final timer = _pendingDeletes.remove(t.id);
    if (timer == null) return; // already deleted for real
    timer.cancel();
    tasks.add(t);
    notifyListeners();
    _scheduleSync();
  }

  // ------------------------------------------------------------------ goals
  Future<String?> addGoal(String title, DateTime? target) async {
    try {
      final data = await api.post('/goals',
          body: {'title': title, if (target != null) 'targetDate': target.toUtc().toIso8601String()});
      goals.insert(0, Goal.fromJson(data as Map<String, dynamic>));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<String?> deleteGoal(Goal g) async {
    final i = goals.indexWhere((x) => x.id == g.id);
    if (i < 0) return null;
    goals.removeAt(i);
    notifyListeners();
    try {
      await api.delete('/goals/${g.id}');
      unawaited(refresh(silent: true)); // tasks that belonged to it lose their goal
      return null;
    } on ApiException catch (e) {
      goals.insert(i.clamp(0, goals.length), g);
      notifyListeners();
      return e.message;
    }
  }
}

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../services/notification_service.dart';

class AppState extends ChangeNotifier {
  final api = ApiClient();
  late SharedPreferences _prefs;

  User? user;
  bool booting = true;
  bool loading = false;
  String? error;
  List<Task> tasks = [];
  List<Goal> goals = [];

  bool get isLoggedIn => user != null;

  // ---- derived views (computed locally so "missed" updates as time passes) ----
  static DateTime _day(int offset) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + offset);
  }

  List<Task> _on(int offset) => tasks.where((t) => !t.dueAt.isBefore(_day(offset)) && t.dueAt.isBefore(_day(offset + 1))).toList()
    ..sort((a, b) => a.dueAt.compareTo(b.dueAt));

  List<Task> get today => _on(0);
  List<Task> get tomorrow => _on(1);
  List<Task> get upcoming => tasks.where((t) => !t.completed && !t.isMissed).toList()..sort((a, b) => a.dueAt.compareTo(b.dueAt));
  List<Task> get missed => tasks.where((t) => t.isMissed).toList()..sort((a, b) => b.dueAt.compareTo(a.dueAt));
  List<Task> get completed => tasks.where((t) => t.completed).toList()..sort((a, b) => b.dueAt.compareTo(a.dueAt));

  Future<void> boot() async {
    _prefs = await SharedPreferences.getInstance();
    final token = _prefs.getString('token');
    final u = _prefs.getString('user');
    if (token != null && u != null) {
      api.token = token;
      user = User.fromJson(jsonDecode(u) as Map<String, dynamic>);
    }
    booting = false;
    notifyListeners();
    if (isLoggedIn) await refresh();
  }

  Future<String?> _authenticate(String path, Map<String, dynamic> body) async {
    try {
      final data = await api.post(path, body: body) as Map<String, dynamic>;
      api.token = data['accessToken'] as String;
      user = User.fromJson(data['user'] as Map<String, dynamic>);
      await _prefs.setString('token', api.token!);
      await _prefs.setString('user', jsonEncode(user!.toJson()));
      notifyListeners();
      await NotificationService.instance.requestPermissions();
      await refresh();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<String?> login(String email, String password) => _authenticate('/auth/login', {'email': email, 'password': password});

  Future<String?> register(String name, String email, String password) async {
    try {
      await api.post('/auth/register', body: {'name': name, 'email': email, 'password': password});
    } on ApiException catch (e) {
      return e.message;
    }
    return login(email, password);
  }

  Future<void> logout() async {
    await _prefs.remove('token');
    await _prefs.remove('user');
    api.token = null;
    user = null;
    tasks = [];
    goals = [];
    await NotificationService.instance.cancelAll();
    notifyListeners();
  }

  Future<void> refresh() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final t = await api.get('/tasks') as List;
      final g = await api.get('/goals') as List;
      tasks = t.map((e) => Task.fromJson(e as Map<String, dynamic>)).toList();
      goals = g.map((e) => Goal.fromJson(e as Map<String, dynamic>)).toList();
      await NotificationService.instance.syncReminders(tasks);
    } on ApiException catch (e) {
      error = e.message;
      if (e.statusCode == 401) await logout();
    }
    loading = false;
    notifyListeners();
  }

  Future<String?> _run(Future<void> Function() action) async {
    try {
      await action();
      await refresh();
      return null;
    } on ApiException catch (e) {
      return e.message;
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
  }) =>
      _run(() => api.post('/tasks', body: {
            'title': title,
            if (description != null && description.isNotEmpty) 'description': description,
            'dueAt': dueAt.toUtc().toIso8601String(),
            'remindBefore': remindBefore,
            'priority': priority,
            'repeat': repeat,
            'goalId': goalId,
          }));

  Future<String?> updateTask(
    Task t, {
    required String title,
    String? description,
    required DateTime dueAt,
    required int remindBefore,
    required String priority,
    required String repeat,
    String? goalId,
  }) =>
      _run(() => api.patch('/tasks/${t.id}', body: {
            'title': title,
            'description': (description == null || description.isEmpty) ? null : description,
            'dueAt': dueAt.toUtc().toIso8601String(),
            'remindBefore': remindBefore,
            'priority': priority,
            'repeat': repeat,
            'goalId': goalId,
          }));

  Future<String?> setDone(Task t, bool done) => _run(() => api.patch('/tasks/${t.id}/${done ? 'complete' : 'reopen'}'));
  Future<String?> deleteTask(Task t) => _run(() => api.delete('/tasks/${t.id}'));

  Future<String?> addGoal(String title, DateTime? target) =>
      _run(() => api.post('/goals', body: {'title': title, if (target != null) 'targetDate': target.toUtc().toIso8601String()}));
  Future<String?> deleteGoal(Goal g) => _run(() => api.delete('/goals/${g.id}'));
}

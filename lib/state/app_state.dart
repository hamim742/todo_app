import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../services/firebase_google.dart';
import '../models/planning.dart';
import '../services/notification_service.dart';
import '../services/planning.dart';
import '../l10n/lang.dart';
import '../services/snooze.dart';
import '../utils/dates.dart';
import '../utils/sign_in_method.dart';

enum StartStatus { starting, ready, failed }

/// Result of a sign-in / sign-up attempt.
class AuthOutcome {
  const AuthOutcome({this.error, this.merged = 0, this.cancelled = false, this.needsSetup = false});
  final String? error;
  final int merged; // tasks moved from this device's guest into the account
  final bool cancelled; // user closed the Google picker
  final bool needsSetup; // Google sign-in isn't configured in this build
  bool get ok => error == null && !cancelled && !needsSetup;
}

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

  // ------------------------------------------------------------------ session & settings
  SessionUser? user;
  bool get isGuest => user == null || user!.isGuest;

  final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);
  int defaultRemind = 0;

  /// Language the microphone listens for: 'bn' or 'en' (null = follow the phone's language).
  String? _voiceLanguage;
  /// New installs speak the UI language; an explicit choice in Settings wins.
  String get voiceLanguage => _voiceLanguage ?? appLang.value.name;

  /// Hijri date shown on the Today header = Umm al-Qura + this many days (Bangladesh usually sees the moon a day later).
  int hijriAdjust = defaultHijriAdjust;
  static const defaultHijriAdjust = -1;

  /// Minutes used by the first "Snooze" button on alarm notifications and highlighted in the in-app sheet.
  int snoozeMinutes = defaultSnoozeMinutes;

  // ------------------------------------------------------------------ daily planning reminder
  PlanningSettings? _planning;

  /// The "plan tomorrow" reminder (default: off, 9:00 PM, 30 minutes).
  PlanningSettings get planning => _planning ?? PlanningSettings.defaults;

  /// A local change the server hasn't confirmed yet (offline); pushed again after the next successful refresh.
  bool _planningDirty = false;
  Timer? _planningTimer;

  /// Set when the user tapped a "plan tomorrow" notification (or the in-app card); HomeScreen consumes it and runs
  /// the voice → new-task flow with tomorrow's date.
  final ValueNotifier<bool> planPending = ValueNotifier(false);
  void requestPlanTomorrow() => planPending.value = true;

  /// Saves the planning reminder: applied and cached on this phone at once, then synced to the account so the web and
  /// other devices follow. Returns an error message when the server could not be reached (the local change stands).
  Future<String?> setPlanning(PlanningSettings next) async {
    final turnedOn = next.enabled && !planning.enabled;
    _planning = next;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setString(kPlanningKey, jsonEncode(next.toJson()));
    _scheduleSync(); // (re)schedule the nudges
    if (turnedOn) unawaited(NotificationService.instance.requestPermissions());
    return _pushPlanning();
  }

  Future<String?> _pushPlanning() async {
    if (api.token == null) return null;
    try {
      await api.patch('/user/me', body: {'planning': planning.toJson()});
      _planningDirty = false;
      return null;
    } on ApiException catch (e) {
      _planningDirty = true;
      return e.message;
    }
  }

  /// Adopts the planning the server sent in a user object. The server wins when it has a value; when it has none we
  /// keep what is on this phone (and push it if it hasn't reached the server yet).
  void _applyServerPlanning(Object? user, {bool clearFirst = false}) {
    if (clearFirst) {
      _planning = null;
      _planningDirty = false;
      unawaited(_p?.remove(kPlanningKey) ?? Future<void>.value());
    }
    if (user is! Map || !user.containsKey('planning')) return;
    final raw = user['planning'];
    if (raw is Map && !_planningDirty) {
      final fromServer = PlanningSettings.fromJson(raw);
      if (fromServer != _planning) {
        _planning = fromServer;
        unawaited(_p?.setString(kPlanningKey, jsonEncode(fromServer.toJson())) ?? Future<bool>.value(false));
        notifyListeners();
        _scheduleSync();
      }
    } else if (raw == null && _planning != null) {
      unawaited(_pushPlanning());
    }
  }

  /// One quiet look at the account's planning setting (so a reminder set on the web also rings on this phone).
  Future<void> refreshPlanning() async {
    if (api.token == null) return;
    try {
      _applyServerPlanning(await api.get('/user/me'));
      if (_planningDirty) await _pushPlanning();
    } on ApiException {
      // offline: keep the cached value
    }
  }

  /// Settings tab index request (e.g. after the session expired); HomeScreen listens.
  final ValueNotifier<int> tabRequest = ValueNotifier(-1);
  VoidCallback? onSessionExpired;

  /// Source of the Google/Firebase ID token. Overridable in tests.
  GoogleIdTokenSource googleAuth = FirebaseGoogleAuth();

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
  List<Task> get completed => tasks.where((t) => t.completed).toList()
    ..sort((a, b) => (b.completedAt ?? b.dueAt).compareTo(a.completedAt ?? a.dueAt));

  // ------------------------------------------------------------------ start / auth
  /// Reads persisted settings; call before runApp so the first frame already has the right theme.
  Future<void> loadSettings() async {
    _p ??= await SharedPreferences.getInstance();
    themeMode.value = parseThemeMode(_p!.getString('themeMode'));
    appLang.value = parseAppLang(_p!.getString(kUiLangKey));
    hijriAdjust = (_p!.getInt(kHijriAdjustKey) ?? defaultHijriAdjust).clamp(-2, 2);
    defaultRemind = _p!.getInt('defaultRemind') ?? 0;
    final vl = _p!.getString('voiceLanguage');
    _voiceLanguage = (vl == 'bn' || vl == 'en') ? vl : null;
    final sn = _p!.getInt(kSnoozeMinutesKey);
    snoozeMinutes = snoozeLengthOptions.contains(sn) ? sn! : defaultSnoozeMinutes;
    final pl = _p!.getString(kPlanningKey);
    if (pl != null) {
      try {
        _planning = PlanningSettings.fromJson(jsonDecode(pl));
      } catch (_) {
        _planning = null;
      }
    }
  }

  static ThemeMode parseThemeMode(String? s) =>
      ThemeMode.values.firstWhere((m) => m.name == s, orElse: () => ThemeMode.system);

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode.value = m;
    await (_p ??= await SharedPreferences.getInstance()).setString('themeMode', m.name);
  }

  static const kUiLangKey = kUiLangPrefKey;
  static const kHijriAdjustKey = 'hijriAdjust';

  /// Switches the whole app's language (applied live) and re-labels scheduled notifications.
  Future<void> setUiLanguage(AppLang lang) async {
    appLang.value = lang;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setString(kUiLangKey, lang.name);
    _scheduleSync();
  }

  Future<void> setHijriAdjust(int days) async {
    hijriAdjust = days.clamp(-2, 2);
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setInt(kHijriAdjustKey, hijriAdjust);
  }

  Future<void> setDefaultRemind(int minutes) async {
    defaultRemind = minutes;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setInt('defaultRemind', minutes);
  }

  Future<void> setVoiceLanguage(String lang) async {
    if (lang != 'bn' && lang != 'en') return;
    _voiceLanguage = lang;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setString('voiceLanguage', lang);
  }

  Future<void> setSnoozeMinutes(int minutes) async {
    if (!snoozeLengthOptions.contains(minutes)) return;
    snoozeMinutes = minutes;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setInt(kSnoozeMinutesKey, minutes);
    _scheduleSync(); // alarm buttons are labelled with this length
  }

  /// How the user signed in this time: 'email' | 'google' (null for guests and for sessions saved before this existed).
  String? signInMethod;

  Future<void> start() async {
    status = StartStatus.starting;
    startError = null;
    notifyListeners();

    _p ??= await SharedPreferences.getInstance();
    api.reauth = _reauth;
    api.token = _p!.getString('token');
    signInMethod = _p!.getString(kSignInMethodKey);
    final savedUser = _p!.getString('user');
    if (savedUser != null) {
      try {
        user = SessionUser.fromJson(jsonDecode(savedUser) as Map<String, dynamic>);
      } catch (_) {
        user = null;
      }
    }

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
    // installs from before accounts / before the server sent `provider`: learn who we are and how we sign in
    if (api.token != null && (user == null || !user!.providerKnown)) unawaited(_loadMe());
    // a planning reminder set elsewhere (web / another phone) reaches this phone shortly after start
    _planningTimer?.cancel();
    _planningTimer = Timer(const Duration(seconds: 2), () => unawaited(refreshPlanning()));
    await refresh();
    _askNotificationPermissionOnce();
  }

  /// Re-reads the profile (name, picture, sign-in method). Silent on failure: the saved user stays.
  Future<void> _loadMe() async {
    final tokenAtStart = api.token;
    try {
      final raw = await api.get('/user/me') as Map<String, dynamic>;
      final me = SessionUser.fromJson(raw);
      if (api.token != tokenAtStart) return; // signed out / switched account while waiting
      user = me;
      _applyServerPlanning(raw);
      await _p?.setString('user', jsonEncode(me.toJson()));
      notifyListeners();
    } on ApiException {
      // keep what we have
    }
  }

  /// Back to a pristine, not-started state (the app state is a global singleton shared by widget tests).
  @visibleForTesting
  void resetForTest() {
    stopTicker();
    for (final t in _pendingDeletes.values) {
      t.cancel();
    }
    _pendingDeletes.clear();
    _p = null;
    signInMethod = null;
    user = null;
    tasks = [];
    goals = [];
    busyIds.clear();
    status = StartStatus.starting;
    startError = null;
    loading = false;
    firstLoadDone = false;
    error = null;
    themeMode.value = ThemeMode.system;
    defaultRemind = 0;
    _voiceLanguage = null;
    appLang.value = defaultAppLang;
    hijriAdjust = defaultHijriAdjust;
    snoozeMinutes = defaultSnoozeMinutes;
    _planning = null;
    _planningDirty = false;
    _planningTimer?.cancel();
    _planningTimer = null;
    planPending.value = false;
    _verificationSentAt = null;
    _verificationSentTo = null;
    api.token = null;
  }

  @visibleForTesting
  void stopTicker() {
    _ticker?.cancel();
    _ticker = null;
    _planningTimer?.cancel();
    _planningTimer = null;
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
    signInMethod = null;
    await p.remove(kSignInMethodKey);
    api.token = data['accessToken'] as String;
    await p.setString('token', api.token!);
    final u = data['user'];
    if (u is Map<String, dynamic>) {
      user = SessionUser.fromJson(u);
      await p.setString('user', jsonEncode(user!.toJson()));
      _applyServerPlanning(u);
    }
    return true;
  }

  // ------------------------------------------------------------------ accounts
  bool _expiring = false;

  Future<bool> _reauth() async {
    if (isGuest) return _guestLogin(); // guests renew silently
    // A real account must never be swapped for an empty guest without telling the user.
    if (!_expiring) {
      _expiring = true;
      unawaited(_expire());
    }
    return false;
  }

  Future<void> _expire() async {
    try {
      await _dropSession();
      notifyListeners();
      try {
        await _guestLogin();
      } on ApiException {
        // offline: the next start() will create the guest
      }
      onSessionExpired?.call();
      await refresh(silent: true);
    } finally {
      _expiring = false;
    }
  }

  /// Forgets the current identity and everything cached for it.
  Future<void> _dropSession() async {
    for (final t in _pendingDeletes.values) {
      t.cancel();
    }
    _pendingDeletes.clear();
    busyIds.clear();
    tasks = [];
    goals = [];
    firstLoadDone = false;
    error = null;
    api.token = null;
    user = null;
    await _p?.remove('token');
    await _p?.remove('user');
    await _p?.remove(kPlanningKey);
    _planning = null; // the reminder belongs to the account, not to the phone
    _planningDirty = false;
    signInMethod = null;
    await _p?.remove(kSignInMethodKey);
    await googleAuth.signOut();
    await NotificationService.instance.cancelAll();
  }

  Future<void> _adopt(Map<String, dynamic> data, {required bool resetData, required String method}) async {
    if (resetData) {
      for (final t in _pendingDeletes.values) {
        t.cancel();
      }
      _pendingDeletes.clear();
      busyIds.clear();
      tasks = [];
      goals = [];
      firstLoadDone = false;
    }
    api.token = data['accessToken'] as String;
    user = SessionUser.fromJson(data['user'] as Map<String, dynamic>);
    await _p!.setString('token', api.token!);
    await _p!.setString('user', jsonEncode(user!.toJson()));
    _applyServerPlanning(data['user'], clearFirst: resetData); // a different account brings its own reminder
    signInMethod = method;
    await _p!.setString(kSignInMethodKey, method);
    notifyListeners();
    unawaited(_loadMe()); // pick up the freshest profile (picture, provider) once after every sign-in
    await refresh(silent: !resetData);
  }

  /// Turns this device's guest into a real account in place — every task and goal stays.
  Future<AuthOutcome> createAccount({required String name, required String email, required String password}) async {
    try {
      final data = await api.post('/auth/upgrade',
          body: {'name': name, 'email': email, 'password': password}, retryOn401: false) as Map<String, dynamic>;
      await _adopt(data, resetData: false, method: signInMethodEmail);
      return const AuthOutcome();
    } on ApiException catch (e) {
      return AuthOutcome(error: e.message);
    }
  }

  Future<AuthOutcome> signIn({required String email, required String password, bool bringTasks = false}) async {
    try {
      final data = await api.post('/auth/login', retryOn401: false, body: {
        'email': email,
        'password': password,
        if (bringTasks && isGuest && api.token != null) 'guestToken': api.token,
      }) as Map<String, dynamic>;
      await _adopt(data, resetData: true, method: signInMethodEmail);
      return AuthOutcome(merged: (data['merged'] as num?)?.toInt() ?? 0);
    } on ApiException catch (e) {
      return AuthOutcome(error: e.message);
    }
  }

  /// Google sign-in. From a guest, this device's tasks always come along (the server keeps them).
  Future<AuthOutcome> signInWithGoogle() async {
    try {
      final idToken = await googleAuth.fetchIdToken();
      final data = await api.post('/auth/google', retryOn401: false, body: {
        'idToken': idToken,
        if (isGuest && api.token != null) 'guestToken': api.token,
      }) as Map<String, dynamic>;
      await _adopt(data, resetData: true, method: signInMethodGoogle);
      return AuthOutcome(merged: (data['merged'] as num?)?.toInt() ?? 0);
    } on GoogleNotConfigured {
      return const AuthOutcome(needsSetup: true);
    } on GoogleCancelled {
      return const AuthOutcome(cancelled: true);
    } on ApiException catch (e) {
      // 503: the backend has no Firebase credentials yet
      return AuthOutcome(error: e.statusCode == 503 ? tr("Google sign-in isn't available right now. Please use email and password, or try again later.", 'Google সাইন-ইন এখন পাওয়া যাচ্ছে না। ইমেইল ও পাসওয়ার্ড ব্যবহার করুন, অথবা পরে আবার চেষ্টা করুন।') : e.message);
    } finally {
      await googleAuth.signOut(); // never leave a Firebase client session behind
    }
  }

  /// Permanently deletes the account (or this guest's data) on the server, then starts a fresh guest.
  /// Returns an error message, or null on success. On failure the user stays signed in.
  Future<String?> deleteAccount() async {
    try {
      await api.delete('/user/me');
    } on ApiException catch (e) {
      return e.message;
    }
    await _dropSession();
    await _p?.remove(kLocalSnoozesKey);
    notifyListeners();
    try {
      await _guestLogin();
    } on ApiException catch (e) {
      startError = e.message;
      status = StartStatus.failed;
      notifyListeners();
      return null; // the account IS deleted; the retry screen will create a new guest
    }
    notifyListeners();
    await refresh();
    return null;
  }

  /// The user's data as the server stores it (for "Export my data").
  Future<({Map<String, dynamic>? data, String? error})> exportData() async {
    try {
      final d = await api.get('/user/me/export');
      return (data: d as Map<String, dynamic>, error: null);
    } on ApiException catch (e) {
      return (data: null, error: e.message);
    }
  }

  Future<void> signOut() async {
    await _dropSession();
    notifyListeners();
    try {
      await _guestLogin();
    } on ApiException catch (e) {
      startError = e.message;
      status = StartStatus.failed;
      notifyListeners();
      return;
    }
    notifyListeners();
    await refresh();
  }

  Future<String?> updateName(String name) async {
    try {
      await api.patch('/user/me', body: {'name': name});
      user = user?.copyWith(name: name);
      if (user != null) await _p?.setString('user', jsonEncode(user!.toJson()));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<String?> changePassword(String oldPassword, String newPassword) async {
    try {
      final data = await api.post('/auth/change-password', body: {'oldPassword': oldPassword, 'newPassword': newPassword});
      // The server signs out every other device; keep this one signed in with the fresh token it returns.
      final fresh = data is Map<String, dynamic> ? data['accessToken'] : null;
      if (fresh is String && fresh.isNotEmpty) {
        api.token = fresh;
        await _p?.setString('token', fresh);
      }
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  // ------------------------------------------------------------- password reset & e-mail confirmation
  /// Asks the server to e-mail a password-reset link (the link opens the website). The server answers the same
  /// way whether or not the address has an account, so success here only means "request accepted".
  Future<String?> forgotPassword(String email) async {
    try {
      await api.post('/auth/forgot-password', retryOn401: false, body: {'email': email.trim(), 'lang': appLang.value.name});
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Minimum gap between two "send the confirmation e-mail again" requests.
  static const verificationCooldown = Duration(seconds: 60);
  DateTime? _verificationSentAt;
  String? _verificationSentTo;

  /// Time left before another confirmation e-mail may be requested for the signed-in address (zero = allowed).
  Duration get verificationCooldownLeft {
    final at = _verificationSentAt;
    if (at == null || _verificationSentTo != user?.email) return Duration.zero;
    final left = verificationCooldown - DateTime.now().difference(at);
    return left.isNegative ? Duration.zero : left;
  }

  /// Sends the confirmation e-mail again. Returns an error message, or null when it was sent (or the address
  /// turned out to be confirmed already — the profile is then refreshed and the reminder disappears).
  Future<String?> sendVerificationEmail() async {
    if (verificationCooldownLeft > Duration.zero) {
      return tr('Please wait a minute before sending another email.', 'আরেকটি ইমেইল পাঠাতে এক মিনিট অপেক্ষা করুন।');
    }
    try {
      final data = await api.post('/auth/send-verification', body: {'lang': appLang.value.name});
      _verificationSentAt = DateTime.now();
      _verificationSentTo = user?.email;
      if (data is Map && data['sent'] == false) await _loadMe(); // already confirmed (e.g. on the website)
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Re-reads the profile when the address is still unconfirmed (called when the app comes back to the
  /// foreground, so the reminder disappears after the user taps the link in the e-mail).
  Future<void> recheckEmailVerification() async {
    if (user?.needsEmailVerification ?? false) await _loadMe();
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
      await _mergeLocalSnoozes();
      firstLoadDone = true;
      error = null;
      _scheduleSync();
      if (_planningDirty) unawaited(_pushPlanning());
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

  /// Snoozes done from a notification (possibly while the app was closed) live in local prefs until
  /// the server knows about them; fold them into the task list so UI and alarms agree.
  Future<void> _mergeLocalSnoozes() async {
    final p = _p;
    if (p == null) return;
    try {
      final local = await loadSnoozes(p);
      if (local.prune(DateTime.now()) > 0) await saveSnoozes(p, local);
      final now = DateTime.now();
      tasks = [for (final t in tasks) applyLocalSnooze(t, local, now)];
    } catch (_) {}
  }

  Future<void> _forgetSnooze(String taskId) async {
    final p = _p;
    if (p == null) return;
    try {
      final local = await loadSnoozes(p);
      if (local.remove(taskId)) await saveSnoozes(p, local);
    } catch (_) {}
  }

  /// Called when a snooze action fired in the notification shade.
  Future<void> onNotificationSnoozed(String taskId) => refresh(silent: true);

  Future<void> _runSync() async {
    _syncRunning = true;
    while (_syncQueued) {
      _syncQueued = false;
      try {
        var forAlarms = List.of(tasks);
        if (_p != null) {
          final local = await loadSnoozes(_p!);
          final now = DateTime.now();
          forAlarms = [for (final t in forAlarms) applyLocalSnooze(t, local, now)];
        }
        await NotificationService.instance.syncReminders(
          forAlarms,
          snoozeMinutes: snoozeMinutes,
          planning: planPlanningNotifications(
            now: DateTime.now(),
            settings: planning,
            tasks: tasks,
            bangla: isBn,
          ),
        );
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
    unawaited(_forgetSnooze(t.id)); // completed/reopened: an old snooze no longer applies
    tasks[i] = original.copyWith(
      completed: done,
      clearSnooze: true,
      completedAt: done ? DateTime.now() : null,
      clearCompletedAt: !done,
    );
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

  /// "Remind me again in [minutes]". Optimistic; the deadline never changes. Returns an error message
  /// (after rolling back) or null. Completed tasks cannot be snoozed.
  Future<String?> snooze(Task t, int minutes) async {
    if (busyIds.contains(t.id)) return null;
    final i = tasks.indexWhere((x) => x.id == t.id);
    if (i < 0) return null;
    final original = tasks[i];
    if (original.completed) return tr('Only pending tasks can be snoozed', 'শুধু বাকি কাজই স্নুজ করা যায়');

    busyIds.add(t.id);
    tasks[i] = original.copyWith(snoozedUntil: DateTime.now().add(Duration(minutes: minutes)));
    notifyListeners();
    _scheduleSync();
    try {
      final data = await api.post('/tasks/${t.id}/snooze', body: {'minutes': minutes});
      _replace(Task.fromJson(data as Map<String, dynamic>));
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
    final timeChanged = dueAt != t.dueAt || remindBefore != t.remindBefore;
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
      if (timeChanged) await _forgetSnooze(t.id); // new time/reminder: the old snooze is meaningless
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
    unawaited(_forgetSnooze(t.id));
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
        onError?.call(tr("Couldn't delete \"${t.title}\": ${e.message}", '"${t.title}" মোছা গেল না: ${e.message}'));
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

  /// Edits a goal's name / target date. Shown instantly, rolled back if the server refuses.
  Future<String?> updateGoal(Goal g, {required String title, DateTime? target}) async {
    final i = goals.indexWhere((x) => x.id == g.id);
    if (i < 0) return null;
    final before = goals[i];
    goals[i] = before.copyWith(title: title, targetDate: target, clearTarget: target == null);
    notifyListeners();
    try {
      final data = await api.patch('/goals/${g.id}', body: {'title': title, 'targetDate': target?.toUtc().toIso8601String()});
      final j = goals.indexWhere((x) => x.id == g.id);
      if (j >= 0 && data is Map<String, dynamic>) goals[j] = Goal.fromJson(data);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      final j = goals.indexWhere((x) => x.id == g.id);
      if (j >= 0) goals[j] = before;
      notifyListeners();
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

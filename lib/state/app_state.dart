import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../models/note.dart';
import '../services/analytics.dart';
import '../services/api_client.dart';
import '../services/device_platform.dart';
import '../services/firebase_google.dart';
import '../services/home_widgets.dart';
import '../services/weekly_nudge.dart';
import '../models/planning.dart';
import '../services/notification_service.dart';
import '../services/offline_store.dart';
import '../services/planning.dart';
import '../l10n/lang.dart';
import '../services/snooze.dart';
import '../utils/alarm_guide.dart';
import '../utils/badges.dart';
import '../utils/dates.dart';
import '../utils/exact_alarm_banner.dart';
import '../utils/prayer_alarms.dart';
import '../utils/prayer_anchor.dart';
import '../utils/prayer_times.dart';
import '../utils/ramadan.dart';
import '../utils/repeat.dart';
import '../utils/sign_in_method.dart';
import '../utils/task_status.dart';

enum StartStatus { starting, ready, failed }

/// Result of a sign-in / sign-up attempt.
/// Result of asking the server to e-mail a 6-digit code (sign-up, password reset, e-mail confirmation).
class CodeRequest {
  const CodeRequest({
    this.error,
    this.statusCode,
    this.email = '',
    this.expiresIn = 600,
    this.resendAfter = 60,
    this.sent = true,
  });
  final String? error;
  final int? statusCode;
  final String email;
  final int expiresIn, resendAfter; // seconds
  final bool sent; // false: nothing to do (already confirmed)
  bool get ok => error == null;
}

CodeRequest _codeRequest(dynamic data, String fallbackEmail) {
  final m = data is Map ? data : const {};
  return CodeRequest(
    email: (m['email'] as String?) ?? fallbackEmail,
    expiresIn: (m['expiresInSeconds'] as num?)?.toInt() ?? 600,
    resendAfter: (m['resendAfterSeconds'] as num?)?.toInt() ?? 60,
    sent: m['sent'] != false,
  );
}

/// Shows a server message for a code step in the UI language when it is one of the known ones.
String localizeAuthError(String msg) {
  // exact server sentences first ("Too many codes today…" must not read as "code expired")
  if (isKnownServerMessage(msg)) return localizeServerMessage(msg);
  final tries = RegExp(r'Incorrect code\.\s*(\d+)\s*tr').firstMatch(msg);
  if (tries != null) {
    final k = int.parse(tries.group(1)!);
    return tr(
      'Incorrect code. $k ${k == 1 ? 'try' : 'tries'} left.',
      'কোডটি ভুল। আর ${n(k)}বার চেষ্টা করতে পারবেন।',
    );
  }
  final wait = RegExp(
    r'wait\s*(\d+)\s*sec',
    caseSensitive: false,
  ).firstMatch(msg);
  if (wait != null) {
    final k = int.parse(wait.group(1)!);
    return tr(
      'Please wait $k seconds before asking for a new code.',
      'নতুন কোড চাইতে ${n(k)} সেকেন্ড অপেক্ষা করুন।',
    );
  }
  final l = msg.toLowerCase();
  if (l.contains('no account found')) {
    return tr(
      'No account found with this email.',
      'এই ইমেইলে কোনো অ্যাকাউন্ট নেই।',
    );
  }
  if (l.contains('expired') || l.contains('too many')) {
    return tr(
      'This code has expired. Please request a new one.',
      'কোডটির মেয়াদ শেষ। নতুন কোড চান।',
    );
  }
  return msg;
}

class AuthOutcome {
  const AuthOutcome({
    this.error,
    this.merged = 0,
    this.cancelled = false,
    this.needsSetup = false,
    this.statusCode,
  });
  final int? statusCode;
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

  /// Notes (নোট), cached and synced like tasks and goals.
  List<Note> notes = [];

  // ------------------------------------------------------------------ offline-first state
  // Design: `tasks` / `goals` are what the UI shows and are cached on the phone per account. Every change is applied
  // here at once and queued as an operation in the outbox (also persisted). The outbox is sent to the server in
  // order whenever we can; when it is empty the server's lists replace the cache. Local changes win until sent.
  List<OutboxOp> _outbox = [];

  /// The account whose data is in memory (cache + outbox are stored under this id).
  String? _cacheOwner;

  /// Bumped when the in-memory account changes, so a request that was in flight for the old one is ignored.
  int _epoch = 0;

  /// Bumped by every local change; a server snapshot fetched before a change must not overwrite it.
  int _mutations = 0;

  /// The last attempt to reach the server failed because there is no connection.
  bool offline = false;

  /// The outbox is being sent right now.
  bool syncing = false;

  /// Changes made on this phone that the server hasn't confirmed yet.
  int get pendingChanges => _outbox.length;

  /// A gentle message when the server refused a queued change (shown once by the home screen).
  final ValueNotifier<String?> syncNotice = ValueNotifier(null);

  /// How long a button waits for the server before it returns and lets the sync finish in the background.
  static const syncWait = Duration(seconds: 4);

  Future<void>? _flushing;
  bool _flushAgain = false;
  bool _wantPull = false;
  DateTime? _nextRetryAt;
  int _retryStep = 0;
  final Map<String, String> _rejected =
      {}; // op key -> message of the server's refusal
  final Map<String, String> _aliases =
      {}; // local id -> server id, for UI objects that still hold the old one

  OfflineStore? _storeInstance;
  OfflineStore? get _store {
    final p = _p;
    if (p == null) return null;
    if (_storeInstance?.prefs != p) _storeInstance = OfflineStore(p);
    return _storeInstance;
  }

  String? get _uid => (user?.id.isNotEmpty ?? false) ? user!.id : null;

  // ------------------------------------------------------------------ session & settings
  SessionUser? user;
  bool get isGuest => user == null || user!.isGuest;

  /// Light unless the user picks dark or "system" in Settings.
  final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.light);
  int defaultRemind = 0;

  /// New tasks ring again this many minutes after their time if still pending (0 = off).
  int defaultRemindAfter = 0;

  /// Language the microphone listens for: 'bn' or 'en' (null = follow the phone's language).
  String? _voiceLanguage;

  /// New installs speak the UI language; an explicit choice in Settings wins.
  String get voiceLanguage => _voiceLanguage ?? appLang.value.name;

  /// Hijri date shown on the Today header = Umm al-Qura + this many days (Bangladesh usually sees the moon a day later).
  int hijriAdjust = defaultHijriAdjust;

  /// Bangladesh sights the moon a day after the Umm al-Qura calendar; main() sets 0 for phones elsewhere.
  static int defaultHijriAdjust = -1;

  /// Minutes used by the first "Snooze" button on alarm notifications and highlighted in the in-app sheet.
  int snoozeMinutes = defaultSnoozeMinutes;

  /// The Friday-evening "your weekly report is ready" notification (on by default).
  bool weeklyReportEnabled = true;
  static const kWeeklyReportKey = 'weeklyReportOn';

  Future<void> setWeeklyReportEnabled(bool on) async {
    weeklyReportEnabled = on;
    notifyListeners();
    _scheduleSync();
    await (_p ??= await SharedPreferences.getInstance()).setBool(
      kWeeklyReportKey,
      on,
    );
  }

  // ------------------------------------------------------------------ badges
  /// Badges earned so far (id → when). Kept on the phone per account, so deleting old tasks never takes one away.
  Map<String, DateTime> earnedBadges = {};
  String? _badgesFor; // which account [earnedBadges] belongs to

  /// Set by the UI: shows "new badge" to the user.
  void Function(BadgeDef badge, int more)? onBadgeEarned;

  String get _badgesKey => 'badgesEarned:${_uid ?? 'guest'}';

  /// The report for the Badges page / profile (live from the tasks + what the phone remembers).
  BadgeReport get badgeReport =>
      computeBadges(tasks, DateTime.now(), earnedBefore: earnedBadges);

  /// Compares the finished tasks with the remembered badges, saves new ones and (if [announce]) tells the user.
  /// Quiet on app start so that existing users aren't greeted with a pile of "new" badges.
  Future<void> checkBadges({bool announce = true}) async {
    try {
      final p = _p ??= await SharedPreferences.getInstance();
      final key = _badgesKey;
      if (_badgesFor != key) {
        _badgesFor = key;
        earnedBadges = {};
        final raw = p.getString(key);
        if (raw != null) {
          try {
            earnedBadges = {
              for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
                e.key: DateTime.parse(e.value as String),
            };
          } catch (_) {}
        }
      }
      final report = computeBadges(
        tasks,
        DateTime.now(),
        earnedBefore: earnedBadges,
      );
      final fresh = [
        for (final b in report.items)
          if (b.earned && !earnedBadges.containsKey(b.def.id)) b,
      ];
      if (fresh.isEmpty) return;
      final now = DateTime.now();
      earnedBadges = {...earnedBadges, for (final b in fresh) b.def.id: now};
      await p.setString(
        key,
        jsonEncode({
          for (final e in earnedBadges.entries)
            e.key: e.value.toIso8601String(),
        }),
      );
      notifyListeners();
      if (announce) {
        // the rarest one first
        fresh.sort((a, b) => b.def.tier.index.compareTo(a.def.tier.index));
        onBadgeEarned?.call(fresh.first.def, fresh.length - 1);
      }
    } catch (_) {
      // badges are a bonus: never break the app over them
    }
  }

  /// Which alarms open full screen over the lock screen: every task by default (a reminder that only shows as a small banner is easy to miss) (and Sehri unless off).
  FullScreenMode fullScreenMode = FullScreenMode.all;
  static const kFullScreenKey = 'fullScreenAlarm';

  Future<void> setFullScreenMode(FullScreenMode m) async {
    fullScreenMode = m;
    notifyListeners();
    _scheduleSync();
    await (_p ??= await SharedPreferences.getInstance()).setString(
      kFullScreenKey,
      m.name,
    );
  }

  /// The tone every alarm rings with; [uri] null = the phone's default alarm tone.
  Future<void> setAlarmTone(String? uri, String? name) =>
      _setAlarmSound((uri: uri, name: name, vibrate: alarmSound.vibrate));

  Future<void> setAlarmVibrate(bool on) =>
      _setAlarmSound((uri: alarmSound.uri, name: alarmSound.name, vibrate: on));

  Future<void> _setAlarmSound(AlarmSoundSettings next) async {
    alarmSound = next;
    notifyListeners();
    final p = _p ??= await SharedPreferences.getInstance();
    next.uri == null
        ? await p.remove(kAlarmSoundKey)
        : await p.setString(kAlarmSoundKey, next.uri!);
    next.name == null
        ? await p.remove(kAlarmSoundNameKey)
        : await p.setString(kAlarmSoundNameKey, next.name!);
    await p.setBool(kAlarmVibrateKey, next.vibrate);
    _scheduleSync(); // every waiting alarm moves to the new channel
    await NotificationService.instance.dropStaleAlarmChannels();
  }

  /// The task behind an alarm (its id may have been swapped for the server's meanwhile).
  Task? taskById(String id) {
    final real = _aliases[id] ?? id;
    return tasks.where((t) => t.id == real).firstOrNull;
  }

  /// "Done" on the full-screen alarm: the same path as the notification's Done button.
  Future<void> completeFromAlarm(String taskId) async {
    final p = _p ??= await SharedPreferences.getInstance();
    await addPendingDone(p, taskId);
    // silence every ring of it (early / at the time / follow-up), not just the one on screen
    await NotificationService.instance.cancelTaskAlarms(taskId);
    await applyPendingDone();
  }

  // ------------------------------------------------------------------ Ramadan mode (device settings)
  /// Show the Sehri/Iftar card on Today during Ramadan (and the days before it).
  bool ramadanEnabled = true;
  String ramadanDistrictId = kDefaultDistrictId;

  /// Minutes before Sehri ends / before Iftar that the alarm rings; null = that alarm is off (the default).
  int? sehriAlarmLead;
  int? iftarAlarmLead;

  District get ramadanDistrict => districtById(ramadanDistrictId);

  /// Prayer times in the task form ("আসরের পরে" chips) and on task cards. Off hides them; anchored tasks keep working.
  bool prayerTimesEnabled = true;

  /// The user's own prayer times (moved by a few minutes, or their mosque's jamaat) and the before/after gap.
  PrayerCustom prayerCustom = PrayerCustom.none;
  static const kPrayerCustomKey = 'prayerCustom';

  Future<void> setPrayerCustom(PrayerCustom c) async {
    if (c == prayerCustom) return;
    prayerCustom = c;
    notifyListeners();
    _scheduleSync(); // alarms + widgets
    unawaited(_realignAnchored()); // "after Asr" tasks follow the new time
    await (_p ??= await SharedPreferences.getInstance()).setString(
      kPrayerCustomKey,
      jsonEncode(c.toJson()),
    );
  }

  /// Per-prayer alarms (all off by default) and how many minutes before the prayer they ring.
  PrayerAlarmSettings prayerAlarms = PrayerAlarmSettings.none;
  static const kPrayerAlarmsKey = 'prayerAlarms';

  /// How many alarm syncs have run (tests wait on this).
  @visibleForTesting
  int syncRuns = 0;

  Future<void> setPrayerAlarms(PrayerAlarmSettings s) async {
    if (s == prayerAlarms) return;
    prayerAlarms = s;
    notifyListeners();
    _scheduleSync();
    unawaited(refreshExactAlarmBanner());
    await (_p ??= await SharedPreferences.getInstance()).setString(
      kPrayerAlarmsKey,
      s.encode(),
    );
  }

  Future<void> setPrayerAlarm(Prayer p, bool on) =>
      setPrayerAlarms(prayerAlarms.toggled(p, on));

  RamadanInfo ramadan([DateTime? now]) =>
      ramadanInfo(now ?? clock(), adjustDays: hijriAdjust);
  bool get showRamadan =>
      ramadanEnabled && showRamadanCard(clock(), adjustDays: hijriAdjust);

  /// "Now" for Ramadan mode; tests pin it so the Today screen doesn't change with the real calendar.
  static DateTime Function() clock = DateTime.now;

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

  // ------------------------------------------------------------------ first-run tour & alarm nudge
  /// Whether the welcome tour may show at all. The test suite switches it off (test/flutter_test_config.dart) and
  /// the tour's own tests switch it on.
  static bool onboardingEnabled = true;
  static const kOnboardedKey = 'onboarded';
  static const kOnboardedAtKey = 'onboardedAt';
  static const kAlarmNudgeKey = 'alarmNudgeDismissed';

  /// A brand-new install that has not finished (or skipped) the welcome tour. Installs that already ran an older
  /// version (they have asked for notifications) never see it.
  bool onboardingPending = false;

  /// "Your phone may stop alarms — check these settings": shown once on Today for brands that do that.
  final ValueNotifier<bool> alarmNudge = ValueNotifier(false);
  DeviceInfo? _device;

  /// The tour was finished or skipped: never show it again (Settings can start it on request).
  Future<void> completeOnboarding({bool skipped = false}) async {
    track(
      skipped
          ? AnalyticsEvent.onboardingSkipped
          : AnalyticsEvent.onboardingDone,
    );
    onboardingPending = false;
    final prefs = _p ??= await SharedPreferences.getInstance();
    await prefs.setBool(kOnboardedKey, true);
    // the tour just covered alarms: the "make sure your alarms ring" card waits a few hours
    await prefs.setInt(kOnboardedAtKey, DateTime.now().millisecondsSinceEpoch);
    notifyListeners();
    unawaited(
      _askNotificationPermissionOnce(),
    ); // skipped the step → still ask once, as before the tour existed
    unawaited(refreshAlarmNudge());
    unawaited(refreshExactAlarmBanner());
  }

  /// The tour's notification step: asks Android / iOS for the permissions now, on the user's button press.
  Future<void> askNotificationsNow() async {
    await (_p ??= await SharedPreferences.getInstance()).setBool(
      'notifAsked',
      true,
    );
    await NotificationService.instance.requestPermissions();
    _scheduleSync();
  }

  /// Decides whether the Today screen shows the alarm nudge: a brand known to stop background alarms, at least one
  /// task, not dismissed before, and no successful alarm test yet.
  Future<void> refreshAlarmNudge() async {
    final p = _p;
    if (p == null || onboardingPending || tasks.isEmpty) {
      alarmNudge.value = false;
      return;
    }
    if (p.getBool(kAlarmNudgeKey) ?? false) {
      alarmNudge.value = false;
      return;
    }
    final onboardedAt = p.getInt(kOnboardedAtKey);
    if (onboardedAt != null &&
        DateTime.now().millisecondsSinceEpoch - onboardedAt <
            const Duration(hours: 6).inMilliseconds) {
      alarmNudge.value = false;
      return;
    }
    _device ??= await DevicePlatform.instance.deviceInfo();
    final d = _device;
    alarmNudge.value =
        d != null &&
        brandKillsAlarms(d.manufacturer, d.brand) &&
        !_lastAlarmTestWorked(p);
  }

  static bool _lastAlarmTestWorked(SharedPreferences p) {
    try {
      final raw = p.getString('alarmTestHistory');
      if (raw == null) return false;
      final list = jsonDecode(raw) as List;
      return list.isNotEmpty && (list.first as Map)['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------ exact-alarm permission banner
  static const kExactBannerDismissedKey = 'exactBannerDismissedAt';

  /// "ঠিক সময়ে বাজাতে অনুমতি দিন" on Today: exact alarms are not allowed (Android 13+ new installs) and something
  /// would ring. See utils/exact_alarm_banner.dart.
  final ValueNotifier<bool> exactAlarmBanner = ValueNotifier(false);
  bool? _exactAllowed;

  /// At least one alarm would ring: a pending task reminder or a prayer alarm.
  bool get hasReminders =>
      prayerAlarms.any || planTaskAlarms(tasks, DateTime.now()).isNotEmpty;

  /// Re-reads the permission (start, new task, back from system settings). When it was just granted, the alarms are
  /// scheduled again so they become exact (the ones already set stay inexact otherwise).
  Future<void> refreshExactAlarmBanner() async {
    final p = _p;
    if (p == null || onboardingPending) {
      exactAlarmBanner.value = false;
      return;
    }
    final allowed =
        (await NotificationService.instance.permissionStatus()).exactAlarms;
    if (_exactAllowed == false && allowed == true) _scheduleSync();
    _exactAllowed = allowed;
    final at = p.getInt(kExactBannerDismissedKey);
    exactAlarmBanner.value = shouldShowExactAlarmBanner(
      exactAllowed: allowed,
      hasReminder: hasReminders,
      dismissedAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
      now: DateTime.now(),
    );
  }

  /// Closed: stays away for [exactBannerSnooze].
  Future<void> dismissExactAlarmBanner() async {
    exactAlarmBanner.value = false;
    await (_p ??= await SharedPreferences.getInstance()).setInt(
      kExactBannerDismissedKey,
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// The nudge is closed (or its screen was opened): it never comes back.
  Future<void> dismissAlarmNudge() async {
    alarmNudge.value = false;
    await (_p ??= await SharedPreferences.getInstance()).setBool(
      kAlarmNudgeKey,
      true,
    );
  }

  /// Saves the planning reminder: applied and cached on this phone at once, then synced to the account so the web and
  /// other devices follow. Returns an error message when the server could not be reached (the local change stands).
  Future<String?> setPlanning(PlanningSettings next) async {
    final turnedOn = next.enabled && !planning.enabled;
    _planning = next;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setString(
      kPlanningKey,
      jsonEncode(next.toJson()),
    );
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
        unawaited(
          _p?.setString(kPlanningKey, jsonEncode(fromServer.toJson())) ??
              Future<bool>.value(false),
        );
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
    return tasks.where((t) => dayDiff(t.dueAt, now) == offset).toList()
      ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
  }

  List<Task> get today => _on(0);
  List<Task> get tomorrow => _on(1);
  List<Task> get upcoming =>
      tasks.where((t) => !t.completed && !t.isMissedNow).toList()
        ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
  List<Task> get missed =>
      tasks.where((t) => t.isMissedNow).toList()
        ..sort((a, b) => b.dueAt.compareTo(a.dueAt));
  List<Task> get completed => tasks.where((t) => t.completed).toList()
    ..sort(
      (a, b) => (b.completedAt ?? b.dueAt).compareTo(a.completedAt ?? a.dueAt),
    );

  // ------------------------------------------------------------------ start / auth
  /// Reads persisted settings; call before runApp so the first frame already has the right theme.
  Future<void> loadSettings() async {
    _p ??= await SharedPreferences.getInstance();
    await Analytics.instance.ensureInit(_p);
    themeMode.value = parseThemeMode(_p!.getString('themeMode'));
    appLang.value = parseAppLang(_p!.getString(kUiLangKey));
    // for the background isolate (notification actions), which can't work the default out itself
    unawaited(_p!.setString(kUiLangAutoPrefKey, defaultAppLang.name));
    hijriAdjust = (_p!.getInt(kHijriAdjustKey) ?? defaultHijriAdjust).clamp(
      -2,
      2,
    );
    defaultRemind = _p!.getInt('defaultRemind') ?? 0;
    defaultRemindAfter = (_p!.getInt('defaultRemindAfter') ?? 0).clamp(0, 1440);
    ramadanEnabled = _p!.getBool(kRamadanOnKey) ?? true;
    ramadanDistrictId = districtById(_p!.getString(kRamadanDistrictKey)).id;
    currentPrayerDistrict = () =>
        ramadanDistrict; // anchors ("আসরের পরে") use the same district
    prayerTimesEnabled = _p!.getBool(kPrayerTimesKey) ?? true;
    try {
      final raw = _p!.getString(kPrayerCustomKey);
      prayerCustom = raw == null
          ? PrayerCustom.none
          : PrayerCustom.fromJson(jsonDecode(raw));
    } catch (_) {
      prayerCustom = PrayerCustom.none;
    }
    currentPrayerCustom = () => prayerCustom;
    prayerAlarms = PrayerAlarmSettings.decode(_p!.getString(kPrayerAlarmsKey));
    final sl = _p!.getInt(kSehriLeadKey), il = _p!.getInt(kIftarLeadKey);
    sehriAlarmLead = kSehriLeadOptions.contains(sl) ? sl : null;
    iftarAlarmLead = kIftarLeadOptions.contains(il) ? il : null;
    final vl = _p!.getString('voiceLanguage');
    _voiceLanguage = (vl == 'bn' || vl == 'en') ? vl : null;
    fullScreenMode = parseFullScreenMode(_p!.getString(kFullScreenKey));
    alarmSound = readAlarmSound(_p!);
    weeklyReportEnabled = _p!.getBool(kWeeklyReportKey) ?? true;
    final sn = _p!.getInt(kSnoozeMinutesKey);
    snoozeMinutes = snoozeLengthOptions.contains(sn)
        ? sn!
        : defaultSnoozeMinutes;
    onboardingPending =
        onboardingEnabled &&
        !(_p!.getBool(kOnboardedKey) ?? false) &&
        !(_p!.getBool('notifAsked') ?? false);
    final pl = _p!.getString(kPlanningKey);
    if (pl != null) {
      try {
        _planning = PlanningSettings.fromJson(jsonDecode(pl));
      } catch (_) {
        _planning = null;
      }
    }
  }

  static ThemeMode parseThemeMode(String? s) => ThemeMode.values.firstWhere(
    (m) => m.name == s,
    orElse: () => ThemeMode.light, // never chosen: light
  );

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode.value = m;
    await (_p ??= await SharedPreferences.getInstance()).setString(
      'themeMode',
      m.name,
    );
  }

  static const kUiLangKey = kUiLangPrefKey;
  static const kHijriAdjustKey = 'hijriAdjust';

  /// Switches the whole app's language (applied live) and re-labels scheduled notifications.
  Future<void> setUiLanguage(AppLang lang) async {
    final changed = appLang.value != lang;
    appLang.value = lang;
    notifyListeners();
    if (changed) track(AnalyticsEvent.languageChanged);
    await (_p ??= await SharedPreferences.getInstance()).setString(
      kUiLangKey,
      lang.name,
    );
    _scheduleSync();
  }

  Future<void> setHijriAdjust(int days) async {
    hijriAdjust = days.clamp(-2, 2);
    notifyListeners();
    _scheduleSync(); // Ramadan alarms and the widgets follow the Hijri date
    await (_p ??= await SharedPreferences.getInstance()).setInt(
      kHijriAdjustKey,
      hijriAdjust,
    );
  }

  static const kRamadanOnKey = 'ramadanOn';
  static const kRamadanDistrictKey = 'ramadanDistrict';
  static const kSehriLeadKey = 'sehriAlarmLead';
  static const kIftarLeadKey = 'iftarAlarmLead';
  static const kRamadanGoalsKey = 'ramadanGoals';
  static const kPrayerTimesKey = 'prayerTimesOn';

  Future<void> setPrayerTimesEnabled(bool on) async {
    prayerTimesEnabled = on;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setBool(
      kPrayerTimesKey,
      on,
    );
  }

  /// Prayer-anchored tasks follow the prayer: its time moves a little every day, and with the district.
  /// Moves each upcoming anchored task to its prayer's moment on its own day (never turning an upcoming task into a
  /// missed one), keeping the anchor.
  bool _realigning = false;
  Future<void> _realignAnchored() async {
    if (_realigning) return;
    _realigning = true;
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      for (final t in List.of(tasks)) {
        if (t.completed || t.anchor == null || t.dueAt.isBefore(today)) {
          continue;
        }
        final target = realignToAnchor(t.dueAt, t.anchor, ramadanDistrict);
        if (target.difference(t.dueAt).inMinutes.abs() < 1) continue;
        if (!target.isAfter(now) && t.dueAt.isAfter(now)) continue;
        // chosen weekdays are stored as UTC days of the task's time: keep the same LOCAL days
        final days = t.repeat == 'weekdays'
            ? localToUtcDays(utcToLocalDays(t.repeatDays, t.dueAt), target)
            : t.repeatDays;
        await updateTask(
          t,
          title: t.title,
          description: t.description,
          dueAt: target,
          remindBefore: t.remindBefore,
          priority: t.priority,
          repeat: t.repeat,
          repeatDays: days,
          goalId: t.goalId,
          anchor: t.anchor,
        );
      }
    } finally {
      _realigning = false;
    }
  }

  Future<void> setRamadanEnabled(bool on) async {
    ramadanEnabled = on;
    notifyListeners();
    _scheduleSync();
    await (_p ??= await SharedPreferences.getInstance()).setBool(
      kRamadanOnKey,
      on,
    );
  }

  Future<void> setRamadanDistrict(String id) async {
    ramadanDistrictId = districtById(id).id;
    notifyListeners();
    _scheduleSync();
    unawaited(_realignAnchored());
    await (_p ??= await SharedPreferences.getInstance()).setString(
      kRamadanDistrictKey,
      ramadanDistrictId,
    );
  }

  /// [minutes] null turns the alarm off.
  Future<void> setFastAlarm(FastEvent e, int? minutes) async {
    final key = e == FastEvent.sehri ? kSehriLeadKey : kIftarLeadKey;
    if (e == FastEvent.sehri) {
      sehriAlarmLead = minutes;
    } else {
      iftarAlarmLead = minutes;
    }
    notifyListeners();
    _scheduleSync();
    final p = _p ??= await SharedPreferences.getInstance();
    minutes == null ? await p.remove(key) : await p.setInt(key, minutes);
  }

  /// Adds a ready-made Ramadan goal and its tasks. Remembers the goal so its daily task stops repeating after Eid.
  Future<String?> addRamadanGoal(RamadanGoal kind) async {
    final now = DateTime.now();
    final r = ramadan(now);
    final tpl = ramadanGoalTemplate(kind, r, ramadanDistrict, now);
    final pending = addGoal(tpl.title, tpl.target);
    final localId = goals.first.id; // addGoal inserts synchronously
    final err = await pending;
    if (err != null) return err;
    final goalId = _aliases[localId] ?? localId;
    for (final t in tpl.tasks) {
      final e = await addTask(
        title: t.title,
        dueAt: t.dueAt,
        repeat: t.repeat,
        goalId: _aliases[goalId] ?? goalId,
      );
      if (e != null) return e;
    }
    final p = _p ??= await SharedPreferences.getInstance();
    final saved = p.getStringList(kRamadanGoalsKey) ?? [];
    await p.setStringList(kRamadanGoalsKey, [
      ...saved,
      '${_aliases[goalId] ?? goalId}|${r.eid.toIso8601String()}',
    ]);
    return null;
  }

  /// After Eid: the Ramadan goals' repeating tasks stop repeating, and occurrences dated on/after Eid go away.
  bool _endingRamadan = false;
  Future<void> _endRamadanRepeats() async {
    final p = _p;
    if (p == null || _endingRamadan) return;
    _endingRamadan = true;
    try {
      await _endRamadanRepeatsNow(p);
    } finally {
      _endingRamadan = false;
    }
  }

  Future<void> _endRamadanRepeatsNow(SharedPreferences p) async {
    final saved = p.getStringList(kRamadanGoalsKey);
    if (saved == null || saved.isEmpty) return;
    final now = DateTime.now();
    final keep = <String>[];
    for (final entry in saved) {
      final parts = entry.split('|');
      final eid = parts.length == 2 ? DateTime.tryParse(parts[1]) : null;
      if (eid == null) continue;
      if (now.isBefore(eid)) {
        keep.add(entry);
        continue;
      }
      final gid = _aliases[parts[0]] ?? parts[0];
      if (isLocalId(gid)) {
        keep.add(entry); // not on the server yet — try again later
        continue;
      }
      for (final t in List.of(tasks)) {
        if (t.goalId != gid || t.completed) continue;
        if (!t.dueAt.isBefore(DateTime(eid.year, eid.month, eid.day))) {
          deleteWithUndo(t);
        } else if (t.repeat != 'none') {
          await updateTask(
            t,
            title: t.title,
            description: t.description,
            dueAt: t.dueAt,
            remindBefore: t.remindBefore,
            priority: t.priority,
            repeat: 'none',
            goalId: t.goalId,
            anchor: t.anchor,
          );
        }
      }
    }
    await p.setStringList(kRamadanGoalsKey, keep);
  }

  Future<void> setDefaultRemind(int minutes) async {
    defaultRemind = minutes;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setInt(
      'defaultRemind',
      minutes,
    );
  }

  Future<void> setDefaultRemindAfter(int minutes) async {
    defaultRemindAfter = minutes;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setInt(
      'defaultRemindAfter',
      minutes,
    );
  }

  Future<void> setVoiceLanguage(String lang) async {
    if (lang != 'bn' && lang != 'en') return;
    _voiceLanguage = lang;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setString(
      'voiceLanguage',
      lang,
    );
  }

  Future<void> setSnoozeMinutes(int minutes) async {
    if (!snoozeLengthOptions.contains(minutes)) return;
    snoozeMinutes = minutes;
    notifyListeners();
    await (_p ??= await SharedPreferences.getInstance()).setInt(
      kSnoozeMinutesKey,
      minutes,
    );
    _scheduleSync(); // alarm buttons are labelled with this length
  }

  /// How the user signed in this time: 'email' | 'google' (null for guests and for sessions saved before this existed).
  String? signInMethod;

  Future<void> start() async {
    status = StartStatus.starting;
    startError = null;
    notifyListeners();

    _p ??= await SharedPreferences.getInstance();
    await Analytics.instance.ensureInit(_p);
    api.reauth = _reauth;
    api.token = _p!.getString('token');
    signInMethod = _p!.getString(kSignInMethodKey);
    final savedUser = _p!.getString('user');
    if (savedUser != null) {
      try {
        user = SessionUser.fromJson(
          jsonDecode(savedUser) as Map<String, dynamic>,
        );
      } catch (_) {
        user = null;
      }
    }

    if (api.token == null) {
      try {
        await _guestLogin();
      } on ApiException catch (e) {
        if (!_canStartOffline(e)) {
          startError = e.message;
          status = StartStatus.failed;
          notifyListeners();
          return;
        }
        _startLocalGuest(); // no connection on the very first start: work on the phone, join the server later
      }
    }

    _attachCache(); // show what this phone has saved right away, even with no connection
    if (firstLoadDone) _scheduleSync(); // alarms ring from the cache

    status = StartStatus.ready;
    _ticker ??= Timer.periodic(const Duration(seconds: 20), (_) => _tick());
    notifyListeners();
    // installs from before accounts / before the server sent `provider`: learn who we are and how we sign in
    if (api.token != null && (user == null || !user!.providerKnown)) {
      unawaited(_loadMe());
    }
    // a planning reminder set elsewhere (web / another phone) reaches this phone shortly after start
    _planningTimer?.cancel();
    _planningTimer = Timer(
      const Duration(seconds: 2),
      () => unawaited(refreshPlanning()),
    );
    track(
      AnalyticsEvent.appOpen,
    ); // (once per cold start; does nothing unless the user opted in)
    if (isLocalOnly) {
      _nextRetryAt = DateTime.now().add(
        const Duration(seconds: 20),
      ); // the ticker tries the server again
    } else {
      await refresh();
    }
    await applyPendingDone(); // "Done" pressed on an alarm while the app was closed
    // the welcome tour asks at its own step (and when it ends); without it we ask once, as always
    if (!onboardingPending) _askNotificationPermissionOnce();
    unawaited(refreshAlarmNudge());
    unawaited(refreshExactAlarmBanner());
  }

  /// Re-reads the profile (name, picture, sign-in method). Silent on failure: the saved user stays.
  Future<void> _loadMe() async {
    final tokenAtStart = api.token;
    try {
      final raw = await api.get('/user/me') as Map<String, dynamic>;
      final me = SessionUser.fromJson(raw);
      if (api.token != tokenAtStart) {
        return; // signed out / switched account while waiting
      }
      user = me;
      _attachCache();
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
    Analytics.instance.resetForTest();
    stopTicker();
    for (final t in _pendingDeletes.values) {
      t.cancel();
    }
    _pendingDeletes.clear();
    _deletedNotes.clear();
    _p = null;
    signInMethod = null;
    user = null;
    tasks = [];
    goals = [];
    notes = [];
    _outbox = [];
    _cacheOwner = null;
    _epoch++;
    _mutations = 0;
    offline = false;
    syncing = false;
    syncNotice.value = null;
    _flushing = null;
    _flushAgain = false;
    _wantPull = false;
    _nextRetryAt = null;
    _retryStep = 0;
    _rejected.clear();
    _aliases.clear();
    busyIds.clear();
    onboardingPending = false;
    alarmNudge.value = false;
    exactAlarmBanner.value = false;
    _exactAllowed = null;
    _device = null;
    status = StartStatus.starting;
    startError = null;
    loading = false;
    firstLoadDone = false;
    error = null;
    themeMode.value = ThemeMode.light;
    defaultRemind = 0;
    defaultRemindAfter = 0;
    _voiceLanguage = null;
    appLang.value = defaultAppLang;
    hijriAdjust = defaultHijriAdjust;
    alarmSound = (uri: null, name: null, vibrate: true);
    snoozeMinutes = defaultSnoozeMinutes;
    _planning = null;
    _planningDirty = false;
    _planningTimer?.cancel();
    _planningTimer = null;
    planPending.value = false;
    _verificationResendAt = null;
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

  // ------------------------------------------------------------------ offline first start
  /// Id prefix of the phone-only guest used until the server has been reached once.
  static const kLocalUserPrefix = 'local-';

  /// Working without any server session yet (first start with no connection). Tasks live on the phone and in the
  /// outbox; the first successful connection creates the guest account and sends them.
  bool get isLocalOnly =>
      api.token == null && (user?.id.startsWith(kLocalUserPrefix) ?? false);

  static bool _canStartOffline(ApiException e) =>
      e.isNetwork || (e.statusCode ?? 0) >= 500;

  void _startLocalGuest() {
    final deviceId = _p!.getString('deviceId') ?? _randomHex(16);
    user = SessionUser(
      id: '$kLocalUserPrefix$deviceId',
      name: tr('Guest', 'গেস্ট'),
      email: 'device${SessionUser.guestSuffix}',
      provider: 'guest',
    );
    offline = true;
    _attachCache();
    firstLoadDone =
        true; // an empty list is a real answer here, not "still loading"
  }

  bool _connecting = false;

  /// Phone-only guest → real guest account. Quiet: on failure it just backs off and tries again later.
  Future<void> _connectLocalGuest() async {
    if (_connecting || !isLocalOnly) return;
    _connecting = true;
    try {
      await _guestLogin();
      offline = false;
      _retryStep = 0;
      _nextRetryAt = null;
      notifyListeners();
    } on ApiException {
      final secs = (20 * pow(2, _retryStep)).clamp(20, 300).toInt();
      _retryStep = min(_retryStep + 1, 6);
      _nextRetryAt = DateTime.now().add(Duration(seconds: secs));
    } finally {
      _connecting = false;
    }
  }

  Future<bool>? _guestInFlight;
  Future<bool> _guestLogin() => _guestInFlight ??= _doGuestLogin().whenComplete(
    () => _guestInFlight = null,
  );

  static String _randomHex(int bytes) {
    final r = Random.secure();
    return List.generate(
      bytes,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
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
    final data = await api.post(
      '/auth/guest',
      body: {'deviceId': id, 'secret': secret},
      retryOn401: false,
    ) as Map<String, dynamic>;
    signInMethod = null;
    await p.remove(kSignInMethodKey);
    api.token = data['accessToken'] as String;
    await p.setString('token', api.token!);
    final u = data['user'];
    if (u is Map<String, dynamic>) {
      user = SessionUser.fromJson(u);
      await p.setString('user', jsonEncode(user!.toJson()));
      final old = _cacheOwner;
      if (old != null && old.startsWith(kLocalUserPrefix) && old != user!.id) {
        // the phone-only guest's tasks and unsent changes now belong to the real guest (sent by the next sync)
        _cacheOwner = user!.id;
        await _persist();
        await _store?.remove(old);
      }
      _attachCache();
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

  /// Forgets the current identity. [forgetCache] also erases this phone's saved copy of the account's tasks (sign-out,
  /// delete account); a session that merely expired keeps it so unsent changes aren't lost when the user signs back in.
  Future<void> _dropSession({bool forgetCache = false}) async {
    final oldOwner = _cacheOwner;
    for (final t in _pendingDeletes.values) {
      t.cancel();
    }
    _pendingDeletes.clear();
    _deletedNotes.clear();
    busyIds.clear();
    tasks = [];
    goals = [];
    notes = [];
    _outbox = [];
    _cacheOwner = null;
    _epoch++;
    offline = false;
    syncing = false;
    _wantPull = false;
    _nextRetryAt = null;
    _retryStep = 0;
    if (forgetCache && oldOwner != null) await _store?.remove(oldOwner);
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

  Future<void> _adopt(
    Map<String, dynamic> data, {
    required bool resetData,
    required String method,
  }) async {
    final oldOwner = _cacheOwner;
    final oldOutboxEmpty = _outbox.isEmpty;
    if (resetData) {
      for (final t in _pendingDeletes.values) {
        t.cancel();
      }
      _pendingDeletes.clear();
      _deletedNotes.clear();
      busyIds.clear();
      tasks = [];
      goals = [];
      notes = [];
      _outbox = [];
      _cacheOwner = null;
      _epoch++;
      offline = false;
      _wantPull = false;
      firstLoadDone = false;
    }
    api.token = data['accessToken'] as String;
    user = SessionUser.fromJson(data['user'] as Map<String, dynamic>);
    if (resetData) {
      _attachCache(); // an account used on this phone before shows its saved tasks at once
      // The previous (guest) data is on the server now; keep nothing of it unless it still has unsent changes.
      if (oldOwner != null && oldOwner != _uid && oldOutboxEmpty) {
        await _store?.remove(oldOwner);
      }
    }
    await _p!.setString('token', api.token!);
    await _p!.setString('user', jsonEncode(user!.toJson()));
    _applyServerPlanning(
      data['user'],
      clearFirst: resetData,
    ); // a different account brings its own reminder
    signInMethod = method;
    await _p!.setString(kSignInMethodKey, method);
    notifyListeners();
    unawaited(_loadMe()); // pick up the freshest profile (picture, provider) once after every sign-in
    await refresh(silent: !resetData);
  }

  /// The secret the server hands back with a sign-up: the code only completes the sign-up this device started,
  /// so someone else typing the same email can never take it over. Kept in memory only.
  String? _signupToken;

  /// Step 1 of sign-up: the server e-mails a 6-digit code. Nothing changes locally until [verifySignup].
  Future<CodeRequest> startSignup({
    required String name,
    required String email,
    required String password,
  }) async {
    await _connectLocalGuest();
    try {
      final data = await api.post(
        '/auth/upgrade',
        body: {
          'name': name,
          'email': email,
          'password': password,
          'lang': appLang.value.name,
        },
        retryOn401: false,
      );
      if (data is Map && data['signupToken'] is String) {
        _signupToken = data['signupToken'] as String;
      }
      return _codeRequest(data, email);
    } on ApiException catch (e) {
      return CodeRequest(
        error: localizeAuthError(e.message),
        statusCode: e.statusCode,
      );
    }
  }

  Future<CodeRequest> resendSignupCode(String email) async {
    try {
      final data = await api.post(
        '/auth/resend-signup-otp',
        body: {
          'email': email,
          'lang': appLang.value.name,
          'signupToken': ?_signupToken,
        },
        retryOn401: false,
      );
      return _codeRequest(data, email);
    } on ApiException catch (e) {
      return CodeRequest(
        error: localizeAuthError(e.message),
        statusCode: e.statusCode,
      );
    }
  }

  /// Step 2 of sign-up: the right code turns this device's guest into the account in place — every task and goal stays.
  Future<AuthOutcome> verifySignup({
    required String email,
    required String otp,
  }) async {
    try {
      final data = await api.post(
        '/auth/verify-signup',
        body: {'email': email, 'otp': otp, 'signupToken': ?_signupToken},
        retryOn401: false,
      ) as Map<String, dynamic>;
      _signupToken = null;
      await _adopt(data, resetData: false, method: signInMethodEmail);
      track(AnalyticsEvent.signedUp);
      return const AuthOutcome();
    } on ApiException catch (e) {
      return AuthOutcome(error: localizeAuthError(e.message));
    }
  }

  Future<AuthOutcome> signIn({
    required String email,
    required String password,
    bool bringTasks = false,
  }) async {
    await _connectLocalGuest();
    if (bringTasks && isGuest) await _flushBeforeLeaving(); // unsent guest changes must reach the server before the merge
    try {
      final data = await api.post(
        '/auth/login',
        retryOn401: false,
        body: {
          'email': email,
          'password': password,
          if (bringTasks && isGuest && api.token != null)
            'guestToken': api.token,
        },
      ) as Map<String, dynamic>;
      await _adopt(data, resetData: true, method: signInMethodEmail);
      return AuthOutcome(merged: (data['merged'] as num?)?.toInt() ?? 0);
    } on ApiException catch (e) {
      return AuthOutcome(error: e.message);
    }
  }

  /// Google sign-in. From a guest, this device's tasks always come along (the server keeps them).
  Future<AuthOutcome> signInWithGoogle() async {
    await _connectLocalGuest();
    if (isGuest) await _flushBeforeLeaving();
    try {
      final idToken = await googleAuth.fetchIdToken();
      final data = await api.post(
        '/auth/google',
        retryOn401: false,
        body: {
          'idToken': idToken,
          if (isGuest && api.token != null) 'guestToken': api.token,
        },
      ) as Map<String, dynamic>;
      await _adopt(data, resetData: true, method: signInMethodGoogle);
      return AuthOutcome(merged: (data['merged'] as num?)?.toInt() ?? 0);
    } on GoogleNotConfigured {
      return const AuthOutcome(needsSetup: true);
    } on GoogleCancelled {
      return const AuthOutcome(cancelled: true);
    } on ApiException catch (e) {
      // 503: the backend has no Firebase credentials yet
      return AuthOutcome(
        error: e.statusCode == 503
            ? tr(
                "Google sign-in isn't available right now. Please use email and password, or try again later.",
                'Google লগইন এখন পাওয়া যাচ্ছে না। ইমেইল ও পাসওয়ার্ড ব্যবহার করুন, অথবা পরে আবার চেষ্টা করুন।',
              )
            : e.message,
      );
    } finally {
      await googleAuth
          .signOut(); // never leave a Firebase client session behind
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
    await _dropSession(forgetCache: true);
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

  /// Best effort: send unsent changes before this identity is left behind (never waits long).
  Future<void> _flushBeforeLeaving() async {
    if (_outbox.isEmpty || api.token == null) return;
    try {
      await flushOutbox().timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  Future<void> signOut() async {
    await _flushBeforeLeaving();
    await _dropSession(
      forgetCache: _outbox.isEmpty,
    ); // keep the saved copy only if changes are still unsent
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
      final data = await api.post(
        '/auth/change-password',
        body: {'oldPassword': oldPassword, 'newPassword': newPassword},
      );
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
  /// Asks the server to e-mail a 6-digit password-reset code. An unknown address answers 404.
  Future<CodeRequest> forgotPassword(String email) async {
    try {
      final data = await api.post(
        '/auth/forgot-password',
        retryOn401: false,
        body: {'email': email.trim(), 'lang': appLang.value.name},
      );
      return _codeRequest(data, email.trim());
    } on ApiException catch (e) {
      return CodeRequest(
        error: localizeAuthError(e.message),
        statusCode: e.statusCode,
      );
    }
  }

  /// Step 2 of a password reset: checks the e-mailed code and returns a short-lived reset ticket (the code is used up).
  Future<({String? error, String? token})> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    try {
      final data = await api.post(
        '/auth/verify-reset-otp',
        retryOn401: false,
        body: {'email': email.trim(), 'otp': otp},
      );
      final token = data is Map ? data['resetToken'] as String? : null;
      if (token == null || token.isEmpty) {
        return (
          error: tr(
            'Something went wrong. Please try again.',
            'কিছু একটা সমস্যা হয়েছে। আবার চেষ্টা করুন।',
          ),
          token: null,
        );
      }
      return (error: null, token: token);
    } on ApiException catch (e) {
      return (error: localizeAuthError(e.message), token: null);
    }
  }

  /// Step 3: sets the new password with the reset ticket and signs the user in (other devices are signed out by the
  /// server). A 400 means the ticket expired ([AuthOutcome.statusCode]).
  Future<AuthOutcome> resetPassword({
    required String resetToken,
    required String password,
  }) async {
    await _connectLocalGuest();
    try {
      final data = await api.post(
        '/auth/reset-password',
        retryOn401: false,
        body: {
          'resetToken': resetToken,
          'password': password,
          'lang': appLang.value.name,
        },
      ) as Map<String, dynamic>;
      await _adopt(data, resetData: true, method: signInMethodEmail);
      return const AuthOutcome();
    } on ApiException catch (e) {
      return AuthOutcome(
        error: localizeAuthError(e.message),
        statusCode: e.statusCode,
      );
    }
  }

  DateTime? _verificationResendAt;
  String? _verificationSentTo;

  /// Seconds-level cooldown before another confirmation code may be requested for the signed-in address.
  Duration get verificationCooldownLeft {
    final at = _verificationResendAt;
    if (at == null || _verificationSentTo != user?.email) return Duration.zero;
    final left = at.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// E-mails a confirmation code to the signed-in address. When the address turns out to be confirmed already
  /// the profile is refreshed (and the reminder disappears): the result then has `sent == false`.
  Future<CodeRequest> sendVerificationCode() async {
    try {
      final data = await api.post(
        '/auth/send-verification',
        body: {'lang': appLang.value.name},
      );
      final r = _codeRequest(data, user?.email ?? '');
      if (!r.sent) {
        await _loadMe();
      } else {
        _verificationResendAt = DateTime.now().add(
          Duration(seconds: r.resendAfter),
        );
        _verificationSentTo = user?.email;
      }
      notifyListeners();
      return r;
    } on ApiException catch (e) {
      return CodeRequest(
        error: localizeAuthError(e.message),
        statusCode: e.statusCode,
      );
    }
  }

  /// Confirms the signed-in address with the e-mailed code. Returns an error message or null.
  Future<String?> verifyEmailCode(String otp) async {
    try {
      await api.post('/auth/verify-email', body: {'otp': otp});
      await _loadMe();
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return localizeAuthError(e.message);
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

  // ------------------------------------------------------------------ cache
  /// Loads the saved tasks / goals / unsent changes of the signed-in account (once per account).
  void _attachCache() {
    final id = _uid;
    if (id == null || _cacheOwner == id) return;
    if (_cacheOwner == null && firstLoadDone) {
      // data already came from the server before we knew whose it is (older sessions): adopt it
      _cacheOwner = id;
      unawaited(_persist());
      return;
    }
    _cacheOwner = id;
    _outbox = [];
    final snap = _store?.load(id);
    if (snap == null) return;
    try {
      tasks = [for (final j in snap.tasks) Task.fromJson(j)];
      goals = [for (final j in snap.goals) Goal.fromJson(j)];
      notes = [for (final j in snap.notes) Note.fromJson(j)];
      _outbox = snap.outbox;
      firstLoadDone = true;
    } catch (_) {
      tasks = [];
      goals = [];
      notes = [];
      _outbox = [];
    }
  }

  Future<void> _persist() async {
    final id = _cacheOwner, store = _store;
    if (id == null || store == null) return;
    // the snapshot is built before the first await, so it reflects the state at this moment
    await store.save(
      id,
      OfflineSnapshot(
        tasks: [for (final t in tasks) t.toJson()],
        goals: [for (final g in goals) g.toJson()],
        notes: [for (final x in notes) x.toJson()],
        outbox: List.of(_outbox),
      ),
    );
  }

  static String _newKey() => _randomHex(8);
  static String _newLocalId() => '$kLocalIdPrefix${_randomHex(8)}';

  void _recountGoals() {
    final now = DateTime.now();
    goals = [for (final g in goals) g.withStatsFrom(tasks, now)];
  }

  /// Queues [op] (already applied to the lists) and saves everything.
  void _enqueue(OutboxOp op) {
    _outbox.add(op);
    _wantPull = _wantPull || op.refresh;
    _mutations++;
    unawaited(_persist());
  }

  // ------------------------------------------------------------------ loading
  Future<void> refresh({bool silent = false}) async {
    if (isLocalOnly) {
      await _connectLocalGuest();
      if (isLocalOnly) {
        offline = true;
        notifyListeners();
        return; // still no server: what is on the phone is the truth
      }
    }
    if (!silent) {
      loading = true;
      error = null;
      notifyListeners();
    }
    try {
      if (_outbox.isNotEmpty) await flushOutbox(); // our changes go first, so the server snapshot includes them
      _wantPull = false;
      if (_outbox.isEmpty) {
        await _pull();
      } else {
        firstLoadDone = true; // still unsent changes (offline): the saved copy is what we show
      }
      error = null;
      if (_planningDirty) unawaited(_pushPlanning());
    } on ApiException catch (e) {
      if (e.isNetwork) offline = true;
      // with saved data on screen "offline" is a normal state, not an error
      if (!silent && !(firstLoadDone && e.isNetwork)) error = e.message;
    }
    loading = false;
    notifyListeners();
  }

  /// Replaces the lists with the server's. Skipped when a local change happened meanwhile or is still unsent.
  Future<void> _pull() async {
    final mutations = _mutations, epoch = _epoch;
    final res = await Future.wait([
      api.get('/tasks'),
      api.get('/goals'),
      _fetchNotes(),
    ]);
    if (epoch != _epoch) return; // signed out / switched account while waiting
    offline = false;
    _retryStep = 0;
    _nextRetryAt = null;
    if (mutations != _mutations || _outbox.isNotEmpty) {
      return; // a newer local change wins; the next sync reconciles
    }
    final fresh = (res[0] as List)
        .map((e) => Task.fromJson(e as Map<String, dynamic>))
        .toList();
    // Don't let a stale server snapshot undo optimistic edits or resurrect pending deletes.
    final local = {for (final t in tasks) t.id: t};
    tasks = [
      for (final t in fresh)
        if (!_pendingDeletes.containsKey(t.id))
          (busyIds.contains(t.id) ? (local[t.id] ?? t) : t),
    ];
    goals = (res[1] as List)
        .map((e) => Goal.fromJson(e as Map<String, dynamic>))
        .toList();
    final freshNotes = res[2];
    if (freshNotes is List) {
      notes = [
        for (final e in freshNotes)
          if (!_pendingDeletes.containsKey((e as Map)['id']))
            Note.fromJson(Map<String, dynamic>.from(e)),
      ];
    }
    await _mergeLocalSnoozes();
    firstLoadDone = true;
    unawaited(checkBadges(announce: false));
    _scheduleSync();
    unawaited(_persist());
    unawaited(_endRamadanRepeats());
    unawaited(_realignAnchored());
  }

  // ------------------------------------------------------------------ sending the outbox
  /// Sends every queued change in order. One run at a time; a call during a run makes it go round again.
  Future<void> flushOutbox() {
    if (_flushing != null) {
      _flushAgain = true;
      return _flushing!;
    }
    return _flushing = _flushLoop().whenComplete(() => _flushing = null);
  }

  Future<void> _flushLoop() async {
    do {
      _flushAgain = false;
      await _flushOnce();
    } while (_flushAgain && _outbox.isNotEmpty);
  }

  /// Sends the queue now, ignoring the retry back-off (used on resume and by the Sync row).
  Future<void> syncNow() async {
    await _kick();
  }

  /// Flush, then (if something asked for it) pull the server's lists. [within] caps how long the caller waits.
  Future<void> _kick({Duration? within}) async {
    final run = flushOutbox();
    if (within == null) {
      await run;
    } else {
      final cap = Completer<void>();
      final timer = Timer(within, () {
        if (!cap.isCompleted) cap.complete();
      });
      try {
        await Future.any([run, cap.future]);
      } finally {
        timer.cancel();
      }
    }
    if (_wantPull && _outbox.isEmpty && _flushing == null) {
      _wantPull = false;
      unawaited(refresh(silent: true));
    }
  }

  static bool _retryable(ApiException e) =>
      e.isNetwork ||
      e.statusCode! >= 500 ||
      e.statusCode == 401 ||
      e.statusCode == 408 ||
      e.statusCode == 429;

  Future<void> _flushOnce() async {
    if (api.token == null || _outbox.isEmpty) return;
    final epoch = _epoch;
    syncing = true;
    notifyListeners();
    var stalled = false;
    try {
      while (_outbox.isNotEmpty && epoch == _epoch) {
        final op = _outbox.first;
        try {
          await _execute(op);
          if (epoch != _epoch) return;
          _outbox.remove(op);
          if (op.refresh || op.attempts > 0) _wantPull = true;
          unawaited(_persist());
          notifyListeners();
        } on ApiException catch (e) {
          if (epoch != _epoch) return;
          if (_retryable(e)) {
            op.attempts++;
            offline = e.isNetwork;
            stalled = true;
            unawaited(_persist());
            break;
          }
          _reject(op, e.message); // the server said no: drop it, keep going
        }
      }
    } finally {
      if (epoch == _epoch) {
        syncing = false;
        if (stalled) {
          // back off: 5 s, 15 s, 45 s … at most 5 minutes (the 20 s ticker re-tries when it's due)
          final secs = (5 * pow(3, _retryStep)).clamp(5, 300).toInt();
          _retryStep = min(_retryStep + 1, 6);
          _nextRetryAt = DateTime.now().add(Duration(seconds: secs));
        } else {
          offline = false;
          _retryStep = 0;
          _nextRetryAt = null;
        }
        notifyListeners();
      }
    }
  }

  /// The server refused [op]: forget it (and what depends on it), tell the user gently, and let a pull restore the truth.
  void _reject(OutboxOp op, String message) {
    _outbox.remove(op);
    _rejected[op.key] = message;
    _wantPull = true;
    if (op.type == 'task.create') {
      tasks.removeWhere((t) => t.id == op.ref);
      _outbox.removeWhere((o) => o.ref == op.ref);
    } else if (op.type == 'goal.create') {
      goals.removeWhere((g) => g.id == op.ref);
      tasks = [
        for (final t in tasks)
          t.goalId == op.ref ? t.copyWith(clearGoal: true) : t,
      ];
      _outbox.removeWhere((o) => o.ref == op.ref);
      for (final o in _outbox) {
        if (o.body['goalId'] == op.ref) o.body['goalId'] = null;
      }
    } else if (op.type == 'note.create') {
      notes.removeWhere((x) => x.id == op.ref);
      _outbox.removeWhere((o) => o.ref == op.ref);
    }
    _recountGoals();
    syncNotice.value = tr(
      "A change couldn't be saved: $message",
      'একটি পরিবর্তন সেভ করা যায়নি: $message',
    );
    unawaited(_persist());
  }

  /// After a create succeeded: the item now has its real id everywhere (lists and queued changes).
  void _remap(String localId, String serverId) {
    tasks = [
      for (final t in tasks)
        t.id == localId
            ? t.copyWith(id: serverId)
            : (t.goalId == localId ? t.copyWith(goalId: serverId) : t),
    ];
    goals = [
      for (final g in goals) g.id == localId ? g.copyWith(id: serverId) : g,
    ];
    notes = [
      for (final x in notes) x.id == localId ? x.copyWith(id: serverId) : x,
    ];
    for (final o in _outbox) {
      if (o.ref == localId) o.ref = serverId;
      if (o.body['goalId'] == localId) o.body['goalId'] = serverId;
    }
    if (busyIds.remove(localId)) busyIds.add(serverId);
    _aliases[localId] = serverId;
  }

  bool _hasQueued(String ref, {OutboxOp? except}) =>
      _outbox.any((o) => o.ref == ref && o != except);

  Map<String, dynamic> _withoutLocalGoal(Map<String, dynamic> body) {
    final b = Map<String, dynamic>.of(body);
    if (isLocalId(b['goalId'] as String?)) b['goalId'] = null;
    return b;
  }

  Future<void> _execute(OutboxOp op) async {
    // A change about something that only ever existed locally (e.g. an edit of a repeat's provisional next task)
    // has nothing to apply to on the server.
    if (isLocalId(op.ref) && !op.isCreate) return;

    switch (op.type) {
      case 'task.create':
        {
          final body = _withoutLocalGoal(op.body);
          // Lost-response safety: the server has no idempotency key. If an earlier attempt may have reached it,
          // look for the task it would have created before creating another. (Residual risk: an identical task
          // created elsewhere in the meantime could be adopted instead — vanishingly rare.)
          Map<String, dynamic>? data = op.sent
              ? await _findCreated('/tasks', body, taskKeys)
              : null;
          if (data == null) {
            op.sent = true;
            await _persist();
            data = await api.post('/tasks', body: body) as Map<String, dynamic>;
          }
          _remap(op.ref, data['id'] as String);
          return;
        }
      case 'goal.create':
        {
          Map<String, dynamic>? data = op.sent
              ? await _findCreated('/goals', op.body, goalKeys)
              : null;
          if (data == null) {
            op.sent = true;
            await _persist();
            data =
                await api.post('/goals', body: op.body) as Map<String, dynamic>;
          }
          _remap(op.ref, data['id'] as String);
          return;
        }
      case 'task.update':
        _applyServerTask(
          op,
          await api.patch('/tasks/${op.ref}', body: _withoutLocalGoal(op.body)),
        );
        return;
      case 'task.complete':
        _applyServerTask(op, await api.patch('/tasks/${op.ref}/complete'));
        return;
      case 'task.reopen':
        _applyServerTask(op, await api.patch('/tasks/${op.ref}/reopen'));
        return;
      case 'task.snooze':
        {
          final until = DateTime.parse(op.body['until'] as String);
          final minutes = (until.difference(DateTime.now()).inSeconds / 60)
              .ceil();
          if (minutes < 1) return; // it already rang: nothing left to snooze
          _applyServerTask(
            op,
            await api.post(
              '/tasks/${op.ref}/snooze',
              body: {'minutes': minutes.clamp(1, 1440)},
            ),
          );
          return;
        }
      case 'task.delete':
        await _ignoring404(() => api.delete('/tasks/${op.ref}'));
        return;
      case 'goal.update':
        {
          final data = await api.patch('/goals/${op.ref}', body: op.body);
          final j = goals.indexWhere((x) => x.id == op.ref);
          if (j >= 0 &&
              data is Map<String, dynamic> &&
              !_hasQueued(op.ref, except: op)) {
            goals[j] = Goal.fromJson(data);
          }
          return;
        }
      case 'goal.delete':
        await _ignoring404(() => api.delete('/goals/${op.ref}'));
        return;
      case 'note.create':
        {
          // the clientId makes a repeated create safe: the server answers with the note it already made
          op.sent = true;
          await _persist();
          var data =
              await api.post('/notes', body: op.body) as Map<String, dynamic>;
          final id = data['id'] as String;
          _remap(op.ref, id);
          // edits merged in while it was on its way (or a retry answered with the first copy): send them now
          final missing = _noteDiff(op.body, data);
          if (missing.isNotEmpty) {
            data = await api.patch(
              '/notes/$id',
              body: missing,
            ) as Map<String, dynamic>;
          }
          _applyServerNote(op, data);
          return;
        }
      case 'note.update':
        {
          var data = await api.patch(
            '/notes/${op.ref}',
            body: op.body,
          ) as Map<String, dynamic>;
          final missing = _noteDiff(op.body, data);
          if (missing.isNotEmpty) {
            data = await api.patch(
              '/notes/${op.ref}',
              body: missing,
            ) as Map<String, dynamic>;
          }
          _applyServerNote(op, data);
          return;
        }
      case 'note.delete':
        await _ignoring404(() => api.delete('/notes/${op.ref}'));
        return;
    }
  }

  /// The fields of [sent] (a queued create / update, possibly changed after it was sent) that the server's note
  /// [got] doesn't have yet. The server trims the title and item texts.
  static Map<String, dynamic> _noteDiff(
    Map<String, dynamic> sent,
    Map<String, dynamic> got,
  ) {
    String items(Object? v) => [
      for (final e in (v as List? ?? const []))
        '${(((e as Map)['text'] as String?) ?? '').trim()}\u0000${e['done'] == true}',
    ].join('\u0001');
    final out = <String, dynamic>{};
    for (final e in sent.entries) {
      final same = switch (e.key) {
        'clientId' => true,
        'title' => ((e.value as String?) ?? '').trim() == (got['title'] ?? ''),
        'items' => items(e.value) == items(got['items']),
        _ => e.value == got[e.key],
      };
      if (!same) out[e.key] = e.value;
    }
    return out;
  }

  /// The server's copy of a note replaces ours unless a newer change of it is still waiting to be sent.
  void _applyServerNote(OutboxOp op, Object? data) {
    if (data is! Map<String, dynamic> || _hasQueued(op.ref, except: op)) return;
    final i = notes.indexWhere((x) => x.id == op.ref);
    if (i >= 0) notes[i] = Note.fromJson(data);
  }

  /// Notes come with the rest of the data; a server without them (or a hiccup) keeps the saved copy.
  Future<Object?> _fetchNotes() async {
    try {
      return await api.get('/notes');
    } on ApiException catch (e) {
      if (e.isNetwork) rethrow;
      return null;
    }
  }

  static const taskKeys = [
    'title',
    'dueAt',
    'priority',
    'repeat',
    'remindBefore',
  ];
  static const goalKeys = ['title', 'targetDate'];

  /// A server item matching [body] that this phone has never seen (so it can only be our own, un-acknowledged create).
  Future<Map<String, dynamic>?> _findCreated(
    String path,
    Map<String, dynamic> body,
    List<String> keys,
  ) async {
    final known = {for (final t in tasks) t.id, for (final g in goals) g.id};
    final list = await api.get(path) as List;
    bool same(Object? a, Object? b) {
      if (a is String && b is String) {
        final da = DateTime.tryParse(a), db = DateTime.tryParse(b);
        if (da != null && db != null) return da.isAtSameMomentAs(db);
      }
      return a == b;
    }

    for (final e in list) {
      final m = e as Map<String, dynamic>;
      if (known.contains(m['id'])) continue;
      if (keys.every((k) => !body.containsKey(k) || same(m[k], body[k]))) {
        return m;
      }
    }
    return null;
  }

  Future<void> _ignoring404(Future<dynamic> Function() call) async {
    try {
      await call();
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow; // already gone (deleted on another device): the goal of the change is met
    }
  }

  void _applyServerTask(OutboxOp op, Object? data) {
    if (data is! Map<String, dynamic> || _hasQueued(op.ref, except: op)) return;
    _replace(Task.fromJson(data));
  }

  void _tick() {
    final now = DateTime.now();
    final crossed = tasks.any(
      (t) =>
          !t.completed && t.dueAt.isAfter(_lastTick) && !t.dueAt.isAfter(now),
    );
    final newDay = dateOnly(now) != dateOnly(_lastTick);
    _lastTick = now;
    if (crossed || newDay) {
      notifyListeners(); // task just became "missed" / day rolled over
    }
    if (isLocalOnly &&
        !_connecting &&
        (_nextRetryAt == null || !now.isBefore(_nextRetryAt!))) {
      unawaited(
        refresh(silent: true),
      ); // first start was offline: join the server once it is reachable
    }
    // unsent changes: try again when the back-off allows
    if (_outbox.isNotEmpty &&
        _flushing == null &&
        api.token != null &&
        (_nextRetryAt == null || !now.isBefore(_nextRetryAt!))) {
      unawaited(_kick());
    }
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

  /// "Done" pressed on an alarm (just now, or while the app was closed): tick those tasks off here, which also
  /// syncs them and creates the next occurrence of a repeating task.
  Future<void> applyPendingDone() async {
    final p = _p;
    if (p == null) return;
    final ids = await takePendingDone(p);
    for (final raw in ids) {
      final id = _aliases[raw] ?? raw;
      final i = tasks.indexWhere((x) => x.id == id);
      if (i < 0 || tasks[i].completed) continue;
      await toggleDone(tasks[i]);
    }
  }

  Future<void> _runSync() async {
    _syncRunning = true;
    while (_syncQueued) {
      _syncQueued = false;
      try {
        var forAlarms = List.of(tasks);
        if (_p != null) {
          final local = await loadSnoozes(_p!);
          final now = DateTime.now();
          forAlarms = [
            for (final t in forAlarms) applyLocalSnooze(t, local, now),
          ];
        }
        syncRuns++;
        await NotificationService.instance.syncReminders(
          forAlarms,
          prayerAlarms: planPrayerAlarms(
            now: clock(),
            district: ramadanDistrict,
            custom: prayerCustom,
            enabled: prayerAlarms.enabled,
            leadMinutes: prayerAlarms.lead,
          ),
          snoozeMinutes: snoozeMinutes,
          planning: planPlanningNotifications(
            now: DateTime.now(),
            settings: planning,
            tasks: tasks,
            bangla: isBn,
          ),
          fullScreen: fullScreenMode,
          weekly: planWeeklyNudges(
            now: DateTime.now(),
            enabled: weeklyReportEnabled,
            hasTasks: tasks.isNotEmpty,
          ),
          ramadan: ramadanEnabled
              ? planRamadanAlarms(
                  now: clock(),
                  r: ramadan(),
                  district: ramadanDistrict,
                  sehriLead: sehriAlarmLead,
                  iftarLead: iftarAlarmLead,
                )
              : const [],
        );
      } catch (_) {}
      try {
        // home-screen widgets: today's tasks and prayer / Sehri-Iftar times
        await pushWidgetData(
          buildWidgetData(
            now: clock(),
            tasks: tasks,
            district: ramadanDistrict,
            hijriAdjust: hijriAdjust,
            ramadanOn: ramadanEnabled,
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

  /// Applies [op] after its local effect: shows the change at once, then waits (briefly) for the server.
  /// Returns the server's refusal message, if it refused; offline or slow means "queued", not an error.
  Future<String?> _commit(OutboxOp op) async {
    _enqueue(op);
    notifyListeners();
    _scheduleSync();
    if (offline) {
      unawaited(_kick()); // don't make the user wait for a request that will most likely time out
    } else {
      await _kick(within: syncWait);
    }
    return _rejected.remove(op.key);
  }

  /// Complete / reopen — also ahead of its day. Applied on the phone at once, queued, and sent when possible. Returns an error message (and rolls back) only if the server refuses.
  Future<String?> toggleDone(Task t) async {
    if (busyIds.contains(t.id)) return null;
    final done = !t.completed;
    final now = DateTime.now();
    final i = tasks.indexWhere((x) => x.id == t.id);
    if (i < 0) return null;
    final original = tasks[i];

    busyIds.add(t.id);
    // done: its early / due / follow-up notifications must not ring (or stay on screen) any more
    if (done) unawaited(NotificationService.instance.cancelTaskAlarms(t.id));
    unawaited(
      _forgetSnooze(t.id),
    ); // completed/reopened: an old snooze no longer applies
    tasks[i] = original.copyWith(
      completed: done,
      clearSnooze: true,
      completedAt: done ? now : null,
      clearCompletedAt: !done,
    );
    // Like the server: completing a repeating task creates its next occurrence. Provisional — the server's own
    // copy replaces it after the sync (it has no queued change of its own, so no duplicate is ever sent).
    final repeats = done && original.repeat != 'none';
    // the server already made the next one (it does when the time passes): don't add a second
    final key = repeatSeriesKey(original);
    final hasNext =
        repeats &&
        tasks.any(
          (x) =>
              !x.completed &&
              x.id != original.id &&
              x.dueAt.isAfter(original.dueAt) &&
              repeatSeriesKey(x) == key,
        );
    Task? next;
    if (repeats && !hasNext) {
      next = original.copyWith(
        id: _newLocalId(),
        completed: false,
        clearSnooze: true,
        clearCompletedAt: true,
        dueAt: realignToAnchor(
          nextOccurrence(
            original.dueAt,
            original.repeat,
            now,
            original.repeatDays,
            original.repeatMonthDay,
          ),
          original.anchor,
        ),
      );
      tasks.add(next);
    }
    _recountGoals();
    notifyListeners();
    try {
      final err = await _commit(
        OutboxOp(
          key: _newKey(),
          type: done ? 'task.complete' : 'task.reopen',
          ref: t.id,
          refresh: repeats,
        ),
      );
      if (err != null) {
        if (next != null) tasks.removeWhere((x) => x.id == next!.id);
        _replace(original);
        _recountGoals();
      } else if (done) {
        track(AnalyticsEvent.taskCompleted);
        unawaited(checkBadges());
      }
      return err;
    } finally {
      busyIds.remove(t.id);
      notifyListeners();
      _scheduleSync();
    }
  }

  /// A missed one-off task, moved in one tap: [tomorrow] = same time tomorrow (its prayer's time if it is tied to
  /// one), otherwise later today — an hour from now, rounded up to the half hour.
  Future<String?> reschedule(Task t, {required bool tomorrow}) {
    final now = DateTime.now();
    DateTime due;
    String? anchor;
    if (tomorrow) {
      due = DateTime(
        now.year,
        now.month,
        now.day + 1,
        t.dueAt.hour,
        t.dueAt.minute,
      );
      anchor = t.anchor;
      if (anchor != null) due = realignToAnchor(due, anchor, ramadanDistrict);
    } else {
      due = laterTodaySlot(now);
    }
    return updateTask(
      t,
      title: t.title,
      description: t.description,
      dueAt: due,
      remindBefore: t.remindBefore,
      priority: t.priority,
      repeat: t.repeat,
      repeatDays: t.repeatDays,
      goalId: t.goalId,
      anchor: anchor,
    );
  }

  /// "Remind me again in [minutes]". Optimistic; the deadline never changes. Returns an error message
  /// (after rolling back) or null. Completed tasks cannot be snoozed.
  Future<String?> snooze(Task t, int minutes) async {
    if (busyIds.contains(t.id)) return null;
    final i = tasks.indexWhere((x) => x.id == t.id);
    if (i < 0) return null;
    final original = tasks[i];
    if (original.completed) {
      return tr(
        'Only pending tasks can be snoozed',
        'শুধু বাকি কাজই স্নুজ করা যায়',
      );
    }

    busyIds.add(t.id);
    final until = DateTime.now().add(Duration(minutes: minutes));
    tasks[i] = original.copyWith(snoozedUntil: until);
    notifyListeners();
    _scheduleSync();
    try {
      final err = await _commit(
        OutboxOp(
          key: _newKey(),
          type: 'task.snooze',
          ref: t.id,
          body: {'until': until.toUtc().toIso8601String()},
        ),
      );
      if (err != null) _replace(original);
      return err;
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
    int remindAfter = 0,
    String priority = 'medium',
    String repeat = 'none',
    List<int> repeatDays = const [],
    String? goalId,
    String? anchor,
    bool viaVoice = false,
  }) async {
    final days = repeat == 'weekdays' ? repeatDays : const <int>[];
    final desc = (description == null || description.isEmpty)
        ? null
        : description;
    final local = Task(
      id: _newLocalId(),
      title: title.trim(),
      description: desc,
      dueAt: dueAt,
      remindBefore: remindBefore,
      remindAfter: remindAfter,
      priority: priority,
      completed: false,
      repeat: repeat,
      repeatDays: days,
      goalId: goalId,
      anchor: anchor,
    );
    tasks.add(local);
    _recountGoals();
    final op = OutboxOp(
      key: _newKey(),
      type: 'task.create',
      ref: local.id,
      refresh: true, // the server's copy (and its goal numbers) replaces the provisional one
      body: {
        'title': title,
        'description': ?desc,
        'dueAt': dueAt.toUtc().toIso8601String(),
        'remindBefore': remindBefore,
        if (remindAfter > 0) 'remindAfter': remindAfter,
        'priority': priority,
        'repeat': repeat,
        if (days.isNotEmpty) 'repeatDays': days,
        'anchor': ?anchor,
        'goalId': goalId,
      },
    );
    // a refusal (e.g. a blank title) removes the provisional task again
    final err = await _commit(op);
    if (err == null) {
      track(
        viaVoice ? AnalyticsEvent.taskCreatedVoice : AnalyticsEvent.taskCreated,
      );
      unawaited(
        refreshAlarmNudge(),
      ); // first task → maybe nudge about alarm settings
      unawaited(refreshExactAlarmBanner());
    }
    return err;
  }

  Future<String?> updateTask(
    Task t, {
    required String title,
    String? description,
    required DateTime dueAt,
    required int remindBefore,

    /// Minutes after the time to ring again; null keeps the task's current value.
    int? remindAfter,
    required String priority,
    required String repeat,
    List<int> repeatDays = const [],
    String? goalId,

    /// The prayer anchor to keep or set ("asr:after"); null = a plain clock time.
    String? anchor,
  }) async {
    final days = repeat == 'weekdays' ? repeatDays : const <int>[];
    final i = tasks.indexWhere((x) => x.id == t.id);
    if (i < 0) return null;
    final original = tasks[i];
    final after = remindAfter ?? original.remindAfter;
    final timeChanged = dueAt != t.dueAt || remindBefore != t.remindBefore;
    final desc = (description == null || description.isEmpty)
        ? null
        : description;
    if (timeChanged) {
      await _forgetSnooze(
        t.id,
      ); // new time/reminder: the old snooze is meaningless
    }
    tasks[i] = original.copyWith(
      title: title,
      description: desc,
      clearDescription: desc == null,
      dueAt: dueAt,
      remindBefore: remindBefore,
      remindAfter: after,
      priority: priority,
      repeat: repeat,
      repeatDays: days,
      goalId: goalId,
      clearGoal: goalId == null,
      clearSnooze: timeChanged,
      anchor: anchor,
      clearAnchor: anchor == null,
    );
    _recountGoals();
    final body = <String, dynamic>{
      'title': title,
      'description': desc,
      'dueAt': dueAt.toUtc().toIso8601String(),
      'remindBefore': remindBefore,
      'remindAfter': after,
      'priority': priority,
      'repeat': repeat,
      'repeatDays': days,
      'anchor': anchor,
      'goalId': goalId,
    };
    // Still waiting to be created: just fold the edit into the create — nothing to send twice.
    final pendingCreate = _outbox
        .where((o) => o.type == 'task.create' && o.ref == t.id && !o.sent)
        .firstOrNull;
    if (pendingCreate != null) {
      pendingCreate.body
        ..clear()
        ..addAll(body);
      if (desc == null) {
        pendingCreate.body.remove(
          'description',
        ); // the create call takes no null description
      }
      _mutations++;
      unawaited(_persist());
      notifyListeners();
      _scheduleSync();
      unawaited(_kick());
      return null;
    }
    final err = await _commit(
      OutboxOp(
        key: _newKey(),
        type: 'task.update',
        ref: t.id,
        body: body,
        refresh: repeat != 'none',
      ),
    );
    if (err != null) {
      _replace(original);
      _recountGoals();
      notifyListeners();
    }
    return err;
  }

  /// Removes the task from the UI at once and only really deletes it after [undoWindow],
  /// so an Undo is a plain local restore (no re-create, same id, same alarm).
  static const undoWindow = Duration(seconds: 4);

  void deleteWithUndo(Task t, {void Function(String message)? onError}) {
    unawaited(_forgetSnooze(t.id));
    tasks.removeWhere((x) => x.id == t.id);
    _recountGoals();
    notifyListeners();
    _scheduleSync();
    _pendingDeletes[t.id] = Timer(undoWindow, () async {
      _pendingDeletes.remove(t.id);
      // the id may have been swapped for the server's while we waited
      final ref = _aliases[t.id] ?? t.id;
      final create = _outbox
          .where((o) => o.type == 'task.create' && o.ref == ref)
          .firstOrNull;
      final neverReachedServer = create != null
          ? !create.sent
          : isLocalId(ref); // unsent create / provisional repeat
      if (neverReachedServer) {
        _outbox.removeWhere(
          (o) => o.ref == ref,
        ); // nothing to delete on the server, nothing left to send
        _mutations++;
        unawaited(_persist());
        return;
      }
      _outbox.removeWhere(
        (o) => o.ref == ref && !o.isCreate,
      ); // the delete makes earlier edits pointless
      final err = await _commit(
        OutboxOp(
          key: _newKey(),
          type: 'task.delete',
          ref: ref,
          refresh: t.goalId != null,
        ),
      );
      if (err != null) {
        tasks.add(t.copyWith(id: _aliases[t.id] ?? t.id));
        _recountGoals();
        notifyListeners();
        _scheduleSync();
        onError?.call(
          tr(
            "Couldn't delete \"${t.title}\": $err",
            '"${t.title}" মোছা গেল না: $err',
          ),
        );
      }
    });
  }

  void undoDelete(Task t) {
    final timer = _pendingDeletes.remove(t.id);
    if (timer == null) return; // already deleted for real
    timer.cancel();
    tasks.add(t.copyWith(id: _aliases[t.id] ?? t.id));
    _recountGoals();
    notifyListeners();
    _scheduleSync();
  }

  // ------------------------------------------------------------------ goals
  Future<String?> addGoal(String title, DateTime? target) async {
    final local = Goal(
      id: _newLocalId(),
      title: title,
      targetDate: target,
      total: 0,
      completed: 0,
      missed: 0,
      pending: 0,
      progress: 0,
    );
    goals.insert(0, local);
    final err = await _commit(
      OutboxOp(
        key: _newKey(),
        type: 'goal.create',
        ref: local.id,
        body: {
          'title': title,
          if (target != null) 'targetDate': target.toUtc().toIso8601String(),
        },
      ),
    );
    if (err == null) track(AnalyticsEvent.goalCreated);
    return err; // a refusal removed the provisional goal (see _reject)
  }

  /// Edits a goal's name / target date. Shown instantly, rolled back if the server refuses.
  Future<String?> updateGoal(
    Goal g, {
    required String title,
    DateTime? target,
  }) async {
    final i = goals.indexWhere((x) => x.id == g.id);
    if (i < 0) return null;
    final before = goals[i];
    goals[i] = before.copyWith(
      title: title,
      targetDate: target,
      clearTarget: target == null,
    );
    final body = {
      'title': title,
      'targetDate': target?.toUtc().toIso8601String(),
    };
    final pendingCreate = _outbox
        .where((o) => o.type == 'goal.create' && o.ref == g.id && !o.sent)
        .firstOrNull;
    if (pendingCreate != null) {
      pendingCreate.body
        ..clear()
        ..addAll({
          'title': title,
          if (target != null) 'targetDate': body['targetDate'],
        });
      _mutations++;
      unawaited(_persist());
      notifyListeners();
      unawaited(_kick());
      return null;
    }
    notifyListeners();
    final err = await _commit(
      OutboxOp(key: _newKey(), type: 'goal.update', ref: g.id, body: body),
    );
    if (err != null) {
      final j = goals.indexWhere((x) => x.id == g.id);
      if (j >= 0) goals[j] = before;
      notifyListeners();
    }
    return err;
  }

  Future<String?> deleteGoal(Goal g) async {
    final i = goals.indexWhere((x) => x.id == g.id);
    if (i < 0) return null;
    goals.removeAt(i);
    // like the server: its tasks stay, without a goal (also in changes still waiting to be sent)
    tasks = [
      for (final t in tasks) t.goalId == g.id ? t.copyWith(clearGoal: true) : t,
    ];
    for (final o in _outbox) {
      if (o.body['goalId'] == g.id) o.body['goalId'] = null;
    }
    final neverSent = _outbox.any(
      (o) => o.type == 'goal.create' && o.ref == g.id && !o.sent,
    );
    _outbox.removeWhere((o) => o.ref == g.id && (neverSent || !o.isCreate));
    if (neverSent) {
      _mutations++;
      unawaited(_persist());
      notifyListeners();
      return null;
    }
    notifyListeners();
    final err = await _commit(
      OutboxOp(key: _newKey(), type: 'goal.delete', ref: g.id, refresh: true),
    );
    if (err != null) {
      goals.insert(i.clamp(0, goals.length), g);
      notifyListeners();
    }
    return err;
  }

  // ------------------------------------------------------------------ notes
  /// The notes as the list shows them: pinned first, then the most recently edited.
  List<Note> get sortedNotes => sortNotes(notes);

  /// A note by id; an id swapped for the server's while a screen held it still finds it.
  Note? noteById(String id) {
    final real = _aliases[id] ?? id;
    return notes.where((x) => x.id == real).firstOrNull;
  }

  /// A change of this note is still waiting for the server (queued, being sent, or offline).
  bool notePending(String id) {
    final ref = _aliases[id] ?? id;
    return _outbox.any((o) => o.ref == ref);
  }

  static Map<String, dynamic> _noteFields({
    String? title,
    String? body,
    List<NoteItem>? items,
    String? color,
    bool clearColor = false,
    bool? pinned,
  }) => {
    'title': ?title,
    'body': ?body,
    if (items != null) 'items': [for (final i in items) i.toJson()],
    if (color != null || clearColor) 'color': color,
    'pinned': ?pinned,
  };

  /// Saves a new note on the phone at once and queues it for the server. Returns its (local) id.
  String addNote({
    String title = '',
    String body = '',
    List<NoteItem> items = const [],
    String? color,
    bool pinned = false,
  }) {
    final now = DateTime.now();
    final local = Note(
      id: _newLocalId(),
      clientId: _randomHex(12),
      title: title,
      body: body,
      items: items,
      color: color,
      pinned: pinned,
      createdAt: now,
      updatedAt: now,
    );
    notes.insert(0, local);
    _enqueue(
      OutboxOp(
        key: _newKey(),
        type: 'note.create',
        ref: local.id,
        body: {
          'clientId': local.clientId,
          ..._noteFields(
            title: title,
            body: body,
            items: items,
            color: color,
            pinned: pinned,
          ),
        },
      ),
    );
    notifyListeners();
    unawaited(_kick());
    return local.id;
  }

  /// Changes the given fields of a note (the others stay). Edits of a note whose create or update is still waiting
  /// to be sent are folded into that change, so typing never piles up requests.
  void updateNote(
    String id, {
    String? title,
    String? body,
    List<NoteItem>? items,
    String? color,
    bool clearColor = false,
    bool? pinned,
  }) {
    final ref = _aliases[id] ?? id;
    final i = notes.indexWhere((x) => x.id == ref);
    if (i < 0) return;
    notes[i] = notes[i].copyWith(
      title: title,
      body: body,
      items: items,
      color: color,
      clearColor: clearColor,
      pinned: pinned,
      updatedAt: DateTime.now(),
    );
    final fields = _noteFields(
      title: title,
      body: body,
      items: items,
      color: color,
      clearColor: clearColor,
      pinned: pinned,
    );
    // Merging is safe even into a change already on its way: once the server answers, whatever it doesn't have yet
    // is sent right after (see _noteDiff).
    final waiting = _outbox
        .where(
          (o) =>
              o.ref == ref &&
              (o.type == 'note.create' || o.type == 'note.update'),
        )
        .firstOrNull;
    if (waiting != null) {
      waiting.body.addAll(fields);
      _mutations++;
      unawaited(_persist());
    } else {
      _enqueue(
        OutboxOp(key: _newKey(), type: 'note.update', ref: ref, body: fields),
      );
    }
    notifyListeners();
    unawaited(_kick());
  }

  /// Removes the note from the UI at once and only really deletes it after [undoWindow] (Undo = a local restore).
  void deleteNoteWithUndo(Note n, {void Function(String message)? onError}) {
    final ref0 = _aliases[n.id] ?? n.id;
    final current = notes.where((x) => x.id == ref0).firstOrNull ?? n;
    notes.removeWhere((x) => x.id == ref0);
    _pendingDeletes[n.id]?.cancel();
    _deletedNotes[n.id] = current;
    notifyListeners();
    _pendingDeletes[n.id] = Timer(undoWindow, () {
      _pendingDeletes.remove(n.id);
      _deletedNotes.remove(n.id);
      final ref = _aliases[n.id] ?? n.id;
      final create = _outbox
          .where((o) => o.type == 'note.create' && o.ref == ref)
          .firstOrNull;
      final neverReachedServer = create != null ? !create.sent : isLocalId(ref);
      if (neverReachedServer) {
        _outbox.removeWhere(
          (o) => o.ref == ref,
        ); // nothing to delete on the server
        _mutations++;
        unawaited(_persist());
        return;
      }
      _outbox.removeWhere((o) => o.ref == ref && !o.isCreate);
      unawaited(
        _commit(OutboxOp(key: _newKey(), type: 'note.delete', ref: ref))
            .then((err) {
              if (err == null) return;
              notes.add(current.copyWith(id: _aliases[n.id] ?? n.id));
              notifyListeners();
              onError?.call(
                tr("Couldn't delete the note: $err", 'নোট মোছা গেল না: $err'),
              );
            }),
      );
    });
  }

  /// The notes waiting for their undo window (id → the note as it was).
  final Map<String, Note> _deletedNotes = {};

  void undoDeleteNote(Note n) {
    final timer = _pendingDeletes.remove(n.id);
    final before = _deletedNotes.remove(n.id);
    if (timer == null) return; // already deleted for real
    timer.cancel();
    final restored = (before ?? n).copyWith(id: _aliases[n.id] ?? n.id);
    if (!notes.any((x) => x.id == restored.id)) notes.add(restored);
    notifyListeners();
  }
}

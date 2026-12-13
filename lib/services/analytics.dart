import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../l10n/lang.dart';

/// The ONLY events the app ever sends (the server rejects anything else). They say what happened, never what the
/// user typed: no titles, no e-mails, no content.
enum AnalyticsEvent {
  appOpen('app_open'),
  onboardingDone('onboarding_done'),
  onboardingSkipped('onboarding_skipped'),
  taskCreated('task_created'),
  taskCreatedVoice('task_created_voice'),
  taskCompleted('task_completed'),
  goalCreated('goal_created'),
  reminderTestOk('reminder_test_ok'),
  reminderTestFailed('reminder_test_failed'),
  signedUp('signed_up'),
  languageChanged('language_changed');

  const AnalyticsEvent(this.wire);
  final String wire;
}

/// Sends one batch; returns the HTTP status code. Replaced in tests.
typedef AnalyticsSender = Future<int> Function(Uri url, String jsonBody);

/// Opt-in, anonymous usage counts (P0-16). Nothing is stored or sent until the user switches it on in Settings.
///  - the only identifier is a random install id, created at opt-in and deleted at opt-out;
///  - requests carry no auth token, no cookies and no account data;
///  - events are queued on the phone while offline (at most [maxQueue]) and sent later;
///  - everything here swallows its own errors: analytics must never break the app.
class Analytics {
  Analytics._();
  static final Analytics instance = Analytics._();

  static const kOptInKey = 'analyticsOptIn';
  static const kInstallIdKey = 'analyticsInstallId';
  static const kQueueKey = 'analyticsQueue';
  static const kAskedKey = 'analyticsAsked';
  static const maxQueue = 200;
  static const maxBatch = 20;
  static const flushDelay = Duration(seconds: 5);

  /// Live opt-in state (the Settings switch listens to it).
  final ValueNotifier<bool> enabled = ValueNotifier(false);

  /// Overridable in tests.
  AnalyticsSender sender = _httpSender;
  String? versionOverride;
  String? platformOverride;

  SharedPreferences? _p;
  final List<String> _queue = [];
  Timer? _timer;
  bool _flushing = false;
  bool _openedThisRun = false;

  bool get optedIn => enabled.value;
  int get queued => _queue.length;

  /// Loads the saved choice once per preferences store (the app calls it from loadSettings and start).
  Future<void> ensureInit(SharedPreferences? prefs) async {
    if (prefs != null && identical(prefs, _p)) return;
    await init(prefs);
  }

  /// Forgets everything held in memory (not the saved choice). Tests use it between cases.
  void resetForTest() {
    _timer?.cancel();
    _timer = null;
    _p = null;
    _queue.clear();
    _flushing = false;
    _openedThisRun = false;
    enabled.value = false;
    sender = _httpSender;
    versionOverride = null;
    platformOverride = null;
  }

  /// Loads the saved choice. Safe to call again (tests do).
  Future<void> init([SharedPreferences? prefs]) async {
    try {
      _timer?.cancel();
      _timer = null;
      _flushing = false;
      _openedThisRun = false;
      _queue.clear();
      final p = _p = prefs ?? await SharedPreferences.getInstance();
      enabled.value = p.getBool(kOptInKey) ?? false;
      if (enabled.value) {
        _queue.addAll(_readQueue(p));
        if (_queue.isNotEmpty) _schedule();
      } else {
        await _wipe(p);
      }
    } catch (_) {
      enabled.value = false;
    }
  }

  /// Whether the one-time "help improve Gochano Life?" card at the end of the tour has been answered already.
  bool get asked => _p?.getBool(kAskedKey) ?? false;
  Future<void> markAsked() async {
    try {
      await _p?.setBool(kAskedKey, true);
    } catch (_) {}
  }

  Future<void> setOptIn(bool on) async {
    try {
      final p = _p ??= await SharedPreferences.getInstance();
      if (on) {
        await p.setBool(kOptInKey, true);
        if (_validId(p.getString(kInstallIdKey)) == null) {
          await p.setString(kInstallIdKey, _randomId());
        }
        enabled.value = true;
      } else {
        enabled.value = false;
        _timer?.cancel();
        _timer = null;
        _queue.clear();
        await _wipe(p);
      }
    } catch (_) {}
  }

  Future<void> _wipe(SharedPreferences p) async {
    await p.remove(kOptInKey);
    await p.remove(kInstallIdKey);
    await p.remove(kQueueKey);
  }

  /// Records an event; does nothing unless the user opted in.
  void track(AnalyticsEvent e) {
    try {
      if (!enabled.value) return;
      if (e == AnalyticsEvent.appOpen) {
        if (_openedThisRun) return; // once per cold start
        _openedThisRun = true;
      }
      _queue.add(e.wire);
      if (_queue.length > maxQueue) {
        _queue.removeRange(0, _queue.length - maxQueue);
      }
      _saveQueue();
      if (_queue.length >= maxBatch) {
        unawaited(flush());
      } else {
        _schedule();
      }
    } catch (_) {}
  }

  void _schedule() {
    _timer ??= Timer(flushDelay, () {
      _timer = null;
      unawaited(flush());
    });
  }

  /// Sends what is queued. A network problem or a 5xx keeps the events for the next try; a 4xx drops that batch
  /// (retrying it would never succeed).
  Future<void> flush() async {
    // one send at a time: a call made while another is in flight waits for it, then sends what is left
    while (_inflight != null) {
      await _inflight;
    }
    final run = _inflight = _flushNow();
    try {
      await run;
    } finally {
      _inflight = null;
    }
  }

  Future<void>? _inflight;

  Future<void> _flushNow() async {
    try {
      _timer?.cancel();
      _timer = null;
      final p = _p;
      if (_flushing || p == null) return;
      if (!enabled.value) {
        _queue.clear();
        return;
      }
      if (_queue.isEmpty) return;
      final id = _validId(p.getString(kInstallIdKey));
      if (id == null) return;
      _flushing = true;
      try {
        while (_queue.isNotEmpty && enabled.value) {
          final batch = _queue.take(maxBatch).toList();
          final version = versionOverride ?? await _version();
          final body = jsonEncode({
            'installId': id,
            'platform':
                platformOverride ?? (Platform.isIOS ? 'ios' : 'android'),
            'lang': appLang.value.name,
            'version': version.substring(0, min(20, version.length)),
            'events': [
              for (final n in batch) {'name': n},
            ],
          });
          final code = await sender(Uri.parse('$apiUrl/events'), body);
          if (code >= 500 || code == 429 || code == 0) break; // try again later
          // sent (2xx), or refused for good (other 4xx): either way this batch is done
          if (enabled.value) {
            _queue.removeRange(0, min(batch.length, _queue.length));
          }
        }
      } finally {
        _flushing = false;
      }
      if (enabled.value) {
        _saveQueue();
        if (_queue.isNotEmpty) _schedule();
      }
    } catch (_) {
      _flushing = false;
    }
  }

  void _saveQueue() {
    try {
      final p = _p;
      if (p != null) unawaited(p.setString(kQueueKey, jsonEncode(_queue)));
    } catch (_) {}
  }

  static List<String> _readQueue(SharedPreferences p) {
    try {
      final raw = p.getString(kQueueKey);
      if (raw == null) return [];
      final known = AnalyticsEvent.values.map((e) => e.wire).toSet();
      return [
        for (final x in jsonDecode(raw) as List)
          if (x is String && known.contains(x)) x,
      ].take(maxQueue).toList();
    } catch (_) {
      return [];
    }
  }

  static String? _cachedVersion;
  static Future<String> _version() async {
    if (_cachedVersion != null) return _cachedVersion!;
    try {
      _cachedVersion = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      _cachedVersion = '1.0.0';
    }
    if (_cachedVersion!.isEmpty) _cachedVersion = '1.0.0';
    return _cachedVersion!;
  }

  static String? _validId(String? s) =>
      s != null && RegExp(r'^[A-Za-z0-9-]{16,64}$').hasMatch(s) ? s : null;

  static String _randomId() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  static Future<int> _httpSender(Uri url, String body) async {
    try {
      // a plain request: no Authorization header, no cookies
      final res = await http
          .post(url, headers: {'Content-Type': 'application/json'}, body: body)
          .timeout(const Duration(seconds: 10));
      return res.statusCode;
    } catch (_) {
      return 0; // offline / timeout: keep the events
    }
  }
}

/// Shorthand used across the app.
void track(AnalyticsEvent e) => Analytics.instance.track(e);

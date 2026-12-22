// What the Ibadat section remembers on this phone: favourites, reading settings (Arabic size, pronunciation /
// meaning on or off) and the tasbih counter (count per dhikr, today's total, lifetime total, the last 30 days,
// each dhikr's own daily counts and the user's own target per dhikr).
// Stored as small JSON strings in SharedPreferences; never synced.

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ibadat.dart';

/// What a tap on the counter did, so the screen can buzz / say something.
enum TasbihEvent {
  /// Just one more.
  counted,

  /// A dhikr reached its target (33, 100, …).
  target,

  /// In a sequence: one phrase finished, the next one starts.
  step,

  /// A whole sequence (33 · 33 · 34) finished.
  done,
}

/// The counter's choice: one dhikr, a sequence of them, or a free count with no target.
/// Stored as `dhikr:<id>`, `seq:<id>` or `free`.
abstract final class TasbihModes {
  static const free = 'free';
  static String dhikr(String id) => 'dhikr:$id';
  static String sequence(String id) => 'seq:$id';
  static const afterSalah = 'seq:after-salah';

  static bool isFree(String m) => m == free;
  static String? dhikrId(String m) =>
      m.startsWith('dhikr:') ? m.substring(6) : null;
  static String? sequenceId(String m) =>
      m.startsWith('seq:') ? m.substring(4) : null;
}

/// Where a count sits: which phrase of the round, how far into it, and how many rounds are finished.
typedef TasbihPosition = ({
  int step,
  int inStep,
  int? stepTarget,
  int rounds,
  bool complete,
});

/// The targets of a mode: one per phrase (33 · 33 · 34 for the after-salah sequence, [100] for one dhikr, empty
/// for a free count). Counting goes on past the end: each finished round starts the next one.
class TasbihPlan {
  const TasbihPlan(this.steps);
  final List<int> steps;

  static const freeCount = TasbihPlan([]);

  bool get isFree => steps.isEmpty;
  int get round => steps.fold(0, (a, b) => a + b);

  /// [count] taps → the phrase on screen. Right after a phrase is finished the next one shows at 0, so the user
  /// sees what to say next; the very end of a round stays full (34/34) until the next tap starts a new round.
  TasbihPosition at(int count) {
    if (isFree || round <= 0) {
      return (
        step: 0,
        inStep: count,
        stepTarget: null,
        rounds: 0,
        complete: false,
      );
    }
    if (count <= 0) {
      return (
        step: 0,
        inStep: 0,
        stepTarget: steps.first,
        rounds: 0,
        complete: false,
      );
    }
    final w = (count - 1) % round + 1; // 1..round
    final rounds = count ~/ round;
    if (w == round) {
      return (
        step: steps.length - 1,
        inStep: steps.last,
        stepTarget: steps.last,
        rounds: rounds,
        complete: true,
      );
    }
    var cum = 0;
    for (var i = 0; i < steps.length; i++) {
      if (w < cum + steps[i]) {
        return (
          step: i,
          inStep: w - cum,
          stepTarget: steps[i],
          rounds: rounds,
          complete: false,
        );
      }
      cum += steps[i];
    }
    return (
      step: steps.length - 1,
      inStep: steps.last,
      stepTarget: steps.last,
      rounds: rounds,
      complete: true,
    );
  }

  /// What reaching [count] means.
  TasbihEvent eventAt(int count) {
    if (isFree || count <= 0) return TasbihEvent.counted;
    final w = (count - 1) % round + 1;
    if (w == round) {
      return steps.length > 1 ? TasbihEvent.done : TasbihEvent.target;
    }
    var cum = 0;
    for (final s in steps) {
      cum += s;
      if (w == cum) return TasbihEvent.step;
    }
    return TasbihEvent.counted;
  }

  /// The plan for [mode] from the content (a free count when the mode is unknown). [targets] are the user's own
  /// targets per dhikr id (one dhikr only — a sequence keeps its fixed 33 · 33 · 34).
  static TasbihPlan of(
    String mode,
    IbadatContent c, {
    Map<String, int> targets = const {},
  }) {
    final d = TasbihModes.dhikrId(mode);
    if (d != null) {
      final x = c.dhikrById(d);
      return x == null ? freeCount : TasbihPlan([targets[d] ?? x.target]);
    }
    final s = TasbihModes.sequenceId(mode);
    if (s != null) {
      final seq = c.sequence(s);
      if (seq == null) return freeCount;
      return TasbihPlan([
        for (final id in seq.steps) c.dhikrById(id)?.target ?? 33,
      ]);
    }
    return freeCount;
  }
}

/// "2026-12-21"
String tasbihDayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class IbadatStore extends ChangeNotifier {
  IbadatStore({this.prefs, DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  /// The app's store. Tests swap in a fresh one (with their own clock).
  static IbadatStore instance = IbadatStore();

  static const kFavsKey = 'ibadat.favourites';
  static const kReadingKey = 'ibadat.reading';
  static const kTasbihKey = 'ibadat.tasbih';

  static const kMinArabic = 22.0, kMaxArabic = 46.0, kDefaultArabic = 30.0;

  /// How many days of tasbih history are kept.
  static const kHistoryDays = 30;

  final DateTime Function() clock;

  /// Injected in tests; otherwise the app's instance, fetched on first use.
  SharedPreferences? prefs;
  Future<void>? _loading;
  bool loaded = false;

  /// Reads the saved state once; safe to call any number of times.
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<SharedPreferences> get _p async =>
      prefs ??= await SharedPreferences.getInstance();

  Future<void> _load() async {
    final p = await _p;
    _favs
      ..clear()
      ..addAll(p.getStringList(kFavsKey) ?? const []);
    try {
      final r = p.getString(kReadingKey);
      if (r != null) {
        final j = (jsonDecode(r) as Map).cast<String, dynamic>();
        arabicSize = ((j['arabicSize'] as num?)?.toDouble() ?? kDefaultArabic)
            .clamp(kMinArabic, kMaxArabic);
        showPron = j['showPron'] as bool? ?? true;
        showMeaning = j['showMeaning'] as bool? ?? true;
      }
    } catch (_) {
      // a damaged value: keep the defaults
    }
    try {
      final t = p.getString(kTasbihKey);
      if (t != null) {
        final j = (jsonDecode(t) as Map).cast<String, dynamic>();
        _counts
          ..clear()
          ..addAll({
            for (final e in ((j['counts'] as Map?) ?? const {}).entries)
              '${e.key}': (e.value as num).toInt(),
          });
        _history
          ..clear()
          ..addAll({
            for (final e in ((j['history'] as Map?) ?? const {}).entries)
              '${e.key}': (e.value as num).toInt(),
          });
        _dhikrDays
          ..clear()
          ..addAll({
            for (final e in ((j['dhikrDays'] as Map?) ?? const {}).entries)
              '${e.key}': {
                for (final d in (e.value as Map).entries)
                  '${d.key}': (d.value as num).toInt(),
              },
          });
        _targets
          ..clear()
          ..addAll({
            for (final e in ((j['targets'] as Map?) ?? const {}).entries)
              if ((e.value as num).toInt() > 0)
                '${e.key}': (e.value as num).toInt(),
          });
        lifetime = (j['lifetime'] as num?)?.toInt() ?? 0;
        mode = j['mode'] as String? ?? mode;
        haptics = j['haptics'] as bool? ?? true;
      }
    } catch (_) {
      // keep what we have
    }
    loaded = true;
    notifyListeners();
  }

  // ------------------------------------------------------------------ favourites
  final List<String> _favs = [];

  /// Favourite item ids, most recently added last.
  List<String> get favourites => List.unmodifiable(_favs);
  bool isFavourite(String id) => _favs.contains(id);

  /// Adds or removes [id]; returns whether it is a favourite now.
  Future<bool> toggleFavourite(String id) async {
    final on = !_favs.remove(id);
    if (on) _favs.add(id);
    notifyListeners();
    await (await _p).setStringList(kFavsKey, List.of(_favs));
    return on;
  }

  // ------------------------------------------------------------------ reading settings
  double arabicSize = kDefaultArabic;
  bool showPron = true;
  bool showMeaning = true;

  Future<void> setArabicSize(double v) {
    arabicSize = v.clamp(kMinArabic, kMaxArabic).toDouble();
    return _saveReading();
  }

  Future<void> setShowPron(bool v) {
    showPron = v;
    return _saveReading();
  }

  Future<void> setShowMeaning(bool v) {
    showMeaning = v;
    return _saveReading();
  }

  Future<void> _saveReading() async {
    notifyListeners();
    await (await _p).setString(
      kReadingKey,
      jsonEncode({
        'arabicSize': arabicSize,
        'showPron': showPron,
        'showMeaning': showMeaning,
      }),
    );
  }

  // ------------------------------------------------------------------ tasbih
  final Map<String, int> _counts = {};
  final Map<String, int> _history = {};
  int lifetime = 0;

  /// The counter's last choice (see [TasbihModes]); the after-salah tasbih to begin with.
  String mode = TasbihModes.afterSalah;
  bool haptics = true;

  int count(String mode) => _counts[mode] ?? 0;

  int get todayTotal => _history[tasbihDayKey(clock())] ?? 0;

  /// The last [days] days, oldest first, today last (0 for days without counting).
  List<({DateTime day, int count})> lastDays(int days) {
    final now = clock();
    return [
      for (var i = days - 1; i >= 0; i--)
        () {
          final d = DateTime(now.year, now.month, now.day - i);
          return (day: d, count: _history[tasbihDayKey(d)] ?? 0);
        }(),
    ];
  }

  /// Saved history, day key → count (for tests and the week row).
  Map<String, int> get history => Map.unmodifiable(_history);

  Future<void> setMode(String m) {
    mode = m;
    return _saveTasbih();
  }

  Future<void> setHaptics(bool on) {
    haptics = on;
    return _saveTasbih();
  }

  // ------------------------------------------------------------------ per dhikr
  /// Dhikr id → day key → count (the same 30 days as [history]).
  final Map<String, Map<String, int>> _dhikrDays = {};

  /// The user's own target per dhikr id (33 / 70 / 100 / 1000 / any number).
  final Map<String, int> _targets = {};

  /// Largest target that can be set.
  static const kMaxTarget = 100000;

  Map<String, int> get targets => Map.unmodifiable(_targets);

  /// The target for [d]: the user's own, else the usual one from the content.
  int targetFor(Dhikr d) => _targets[d.id] ?? d.target;

  /// Sets (or with null / the usual count, clears) the user's target for [dhikrId].
  Future<void> setTarget(String dhikrId, int? target, {int? usual}) {
    if (target == null || target <= 0 || target == usual) {
      _targets.remove(dhikrId);
    } else {
      _targets[dhikrId] = target.clamp(1, kMaxTarget);
    }
    return _saveTasbih();
  }

  /// How many times [dhikrId] was said today ("আজ আস্তাগফিরুল্লাহ: ৩৪০").
  int dhikrToday(String dhikrId) =>
      _dhikrDays[dhikrId]?[tasbihDayKey(clock())] ?? 0;

  /// How many times [dhikrId] was said in the last [days] days, today included.
  int dhikrLastDays(String dhikrId, [int days = 7]) {
    final m = _dhikrDays[dhikrId];
    if (m == null) return 0;
    final now = clock();
    var sum = 0;
    for (var i = 0; i < days; i++) {
      sum += m[tasbihDayKey(DateTime(now.year, now.month, now.day - i))] ?? 0;
    }
    return sum;
  }

  /// One tap on the counter in [mode] (planned by [plan]). [dhikrId] is the phrase that was said (null for a free
  /// count), counted on its own for "today" and "last 7 days".
  TasbihEvent tap(String mode, TasbihPlan plan, {String? dhikrId}) {
    final c = count(mode) + 1;
    _counts[mode] = c;
    final key = tasbihDayKey(clock());
    _history[key] = (_history[key] ?? 0) + 1;
    if (dhikrId != null) {
      final m = _dhikrDays.putIfAbsent(dhikrId, () => {});
      m[key] = (m[key] ?? 0) + 1;
    }
    lifetime++;
    _prune();
    unawaited(_saveTasbih());
    return plan.eventAt(c);
  }

  /// Takes the last tap back (also off today's and the lifetime total, and off [dhikrId]'s count of today).
  /// False when there was nothing to undo.
  bool undo(String mode, {String? dhikrId}) {
    final c = count(mode);
    if (c <= 0) return false;
    _counts[mode] = c - 1;
    final key = tasbihDayKey(clock());
    final t = _history[key] ?? 0;
    if (t > 0) _history[key] = t - 1;
    final m = dhikrId == null ? null : _dhikrDays[dhikrId];
    if (m != null && (m[key] ?? 0) > 0) m[key] = m[key]! - 1;
    if (lifetime > 0) lifetime--;
    unawaited(_saveTasbih());
    return true;
  }

  /// Back to zero for [mode]; today's and the lifetime totals keep what was said.
  Future<void> reset(String mode) {
    _counts.remove(mode);
    return _saveTasbih();
  }

  void _prune() {
    final now = clock();
    final oldest = tasbihDayKey(
      DateTime(now.year, now.month, now.day - (kHistoryDays - 1)),
    );
    _history.removeWhere(
      (k, v) => k.compareTo(oldest) < 0 || (v <= 0 && k != tasbihDayKey(now)),
    );
    for (final m in _dhikrDays.values) {
      m.removeWhere((k, v) => k.compareTo(oldest) < 0 || v <= 0);
    }
    _dhikrDays.removeWhere((_, m) => m.isEmpty);
  }

  Future<void> _saveTasbih() async {
    notifyListeners();
    await (await _p).setString(
      kTasbihKey,
      jsonEncode({
        'counts': _counts,
        'history': _history,
        'dhikrDays': _dhikrDays,
        'targets': _targets,
        'lifetime': lifetime,
        'mode': mode,
        'haptics': haptics,
      }),
    );
  }
}

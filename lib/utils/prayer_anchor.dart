// Prayer-anchored times: "আসরের পরে", "মাগরিবের আগে", "after Isha".
//
// A task can be tied to a prayer instead of a clock time. It is stored as `anchor` = "<prayer>:<when>"
// (e.g. "asr:after"); its dueAt is always the concrete moment for that day in the user's district, so the
// server, the website and the alarms keep working with a plain date-time. Because prayer times move a little every
// day, the app re-derives dueAt for anchored tasks (repeats, district changes) — see AppState._realignAnchored.

import 'package:intl/intl.dart';

import '../l10n/lang.dart';
import 'prayer_times.dart';

enum AnchorWhen { before, at, after }

// ------------------------------------------------------------------ the user's own prayer times

/// One prayer as the user wants it: the calculated time moved by [offset] minutes, or a [fixed] clock time
/// (e.g. their mosque's jamaat), as minutes after midnight.
class PrayerAdjust {
  const PrayerAdjust({this.offset = 0, this.fixed});
  final int offset;
  final int? fixed;

  bool get isDefault => offset == 0 && fixed == null;

  Map<String, dynamic> toJson() => {
    if (offset != 0) 'offset': offset,
    'fixed': ?fixed,
  };

  static PrayerAdjust fromJson(Object? j) {
    if (j is! Map) return const PrayerAdjust();
    final o = j['offset'], f = j['fixed'];
    return PrayerAdjust(
      offset: o is num ? o.toInt().clamp(-60, 60) : 0,
      fixed: f is num && f >= 0 && f < 24 * 60 ? f.toInt() : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PrayerAdjust && other.offset == offset && other.fixed == fixed;

  @override
  int get hashCode => Object.hash(offset, fixed);
}

/// The user's prayer-time settings: per-prayer adjustments and how far "before / after" a prayer means.
class PrayerCustom {
  const PrayerCustom({this.adjust = const {}, this.gap = kDefaultAnchorGap});
  final Map<Prayer, PrayerAdjust> adjust;

  /// Minutes for "before" / "after" a prayer.
  final int gap;

  static const none = PrayerCustom();

  PrayerAdjust of(Prayer p) => adjust[p] ?? const PrayerAdjust();

  PrayerCustom withAdjust(Prayer p, PrayerAdjust a) => PrayerCustom(
    adjust: {...adjust, p: a}..removeWhere((_, v) => v.isDefault),
    gap: gap,
  );

  PrayerCustom withGap(int g) => PrayerCustom(adjust: adjust, gap: g);

  Map<String, dynamic> toJson() => {
    'gap': gap,
    for (final e in adjust.entries)
      if (!e.value.isDefault) e.key.name: e.value.toJson(),
  };

  static PrayerCustom fromJson(Object? j) {
    if (j is! Map) return none;
    final g = j['gap'];
    return PrayerCustom(
      gap: g is num && kAnchorGapOptions.contains(g.toInt())
          ? g.toInt()
          : kDefaultAnchorGap,
      adjust: {
        for (final p in Prayer.values)
          if (!PrayerAdjust.fromJson(j[p.name]).isDefault)
            p: PrayerAdjust.fromJson(j[p.name]),
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PrayerCustom &&
      other.gap == gap &&
      other.adjust.length == adjust.length &&
      adjust.entries.every((e) => other.adjust[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    gap,
    Object.hashAll(adjust.entries.map((e) => Object.hash(e.key, e.value))),
  );
}

const kDefaultAnchorGap = 30;
const kAnchorGapOptions = [10, 15, 20, 30, 45, 60];

/// The user's prayer settings (set by AppState; none by default).
PrayerCustom Function() currentPrayerCustom = () => PrayerCustom.none;

/// When [p] is on [day] for this user: the calculated start, moved or replaced by their setting.
DateTime prayerStartFor(
  DateTime day,
  Prayer p,
  District district, [
  PrayerCustom? custom,
]) {
  final a = (custom ?? currentPrayerCustom()).of(p);
  final fixed = a.fixed;
  if (fixed != null) {
    return DateTime(day.year, day.month, day.day, fixed ~/ 60, fixed % 60);
  }
  return prayerTimes(day, district)[p].add(Duration(minutes: a.offset));
}

/// Minutes between the prayer and the reminder. "Before" / "after" use the user's gap (default 30);
/// Maghrib is short and right at sunset, so "after Maghrib" is at most 20 minutes.
int anchorOffsetMinutes(Prayer p, AnchorWhen w, [PrayerCustom? custom]) {
  final gap = (custom ?? currentPrayerCustom()).gap;
  return switch (w) {
    AnchorWhen.before => -gap,
    AnchorWhen.at => 0,
    AnchorWhen.after => p == Prayer.maghrib && gap > 20 ? 20 : gap,
  };
}

/// "দুপুর ১১:৫৬" — like [timeLabel] but with the part of the day Bangladeshis use for that prayer:
/// Dhuhr is always দুপুর and Maghrib (and Iftar) সন্ধ্যা, whatever the clock says.
String prayerTimeLabel(Prayer p, DateTime at) {
  if (!isBn) return DateFormat('h:mm a').format(at);
  final h12 = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final clock = bnDigits('$h12:${at.minute.toString().padLeft(2, '0')}');
  final part = switch (p) {
    Prayer.dhuhr => 'দুপুর',
    Prayer.maghrib => 'সন্ধ্যা',
    _ =>
      at.hour < 4
          ? 'রাত'
          : at.hour < 6
          ? 'ভোর'
          : at.hour < 12
          ? 'সকাল'
          : at.hour < 15
          ? 'দুপুর'
          : at.hour < 18
          ? 'বিকাল'
          : at.hour < 20
          ? 'সন্ধ্যা'
          : 'রাত',
  };
  return '$part $clock';
}

/// Iftar is at Maghrib: "সন্ধ্যা ৫:৫৮", never "বিকাল".
String iftarTimeLabel(DateTime at) => prayerTimeLabel(Prayer.maghrib, at);

class PrayerAnchor {
  const PrayerAnchor(this.prayer, this.when);
  final Prayer prayer;
  final AnchorWhen when;

  /// "asr:after" — the stored form.
  String encode() => '${prayer.name}:${when.name}';

  static PrayerAnchor? parse(String? s) {
    if (s == null) return null;
    final parts = s.split(':');
    if (parts.length != 2) return null;
    final p = Prayer.values.where((x) => x.name == parts[0]).firstOrNull;
    final w = AnchorWhen.values.where((x) => x.name == parts[1]).firstOrNull;
    return (p == null || w == null) ? null : PrayerAnchor(p, w);
  }

  /// The reminder moment on [day] in [district], with the user's own prayer times.
  DateTime timeOn(DateTime day, District district, [PrayerCustom? custom]) =>
      prayerStartFor(
        day,
        prayer,
        district,
        custom,
      ).add(Duration(minutes: anchorOffsetMinutes(prayer, when, custom)));

  /// "আসরের পরে" / "After Asr".
  String get label => anchorLabel(prayer, when);

  @override
  bool operator ==(Object other) =>
      other is PrayerAnchor && other.prayer == prayer && other.when == when;

  @override
  int get hashCode => Object.hash(prayer, when);

  @override
  String toString() => encode();
}

/// "ফজর" / "Fajr".
String prayerName(Prayer p) => switch (p) {
  Prayer.fajr => tr('Fajr', 'ফজর'),
  Prayer.dhuhr => tr('Dhuhr', 'যোহর'),
  Prayer.asr => tr('Asr', 'আসর'),
  Prayer.maghrib => tr('Maghrib', 'মাগরিব'),
  Prayer.isha => tr('Isha', 'এশা'),
};

/// Genitive Bangla forms used before আগে / পরে / সময়.
const _bnOf = {
  Prayer.fajr: 'ফজরের',
  Prayer.dhuhr: 'যোহরের',
  Prayer.asr: 'আসরের',
  Prayer.maghrib: 'মাগরিবের',
  Prayer.isha: 'এশার',
};

String anchorLabel(Prayer p, AnchorWhen w) {
  if (isBn) {
    return switch (w) {
      AnchorWhen.before => '${_bnOf[p]} আগে',
      AnchorWhen.at => '${_bnOf[p]} সময়',
      AnchorWhen.after => '${_bnOf[p]} পরে',
    };
  }
  return switch (w) {
    AnchorWhen.before => 'Before ${_enName[p]}',
    AnchorWhen.at => 'At ${_enName[p]}',
    AnchorWhen.after => 'After ${_enName[p]}',
  };
}

const _enName = {
  Prayer.fajr: 'Fajr',
  Prayer.dhuhr: 'Dhuhr',
  Prayer.asr: 'Asr',
  Prayer.maghrib: 'Maghrib',
  Prayer.isha: 'Isha',
};

/// The district used to turn anchors into times (set by AppState from the user's setting; Dhaka by default).
District Function() currentPrayerDistrict = () =>
    districtById(kDefaultDistrictId);

/// [d] moved to the anchor's moment on the same calendar day; [d] itself when there is no (valid) anchor.
DateTime realignToAnchor(DateTime d, String? anchor, [District? district]) {
  final a = PrayerAnchor.parse(anchor);
  if (a == null) return d;
  return a.timeOn(
    DateTime(d.year, d.month, d.day),
    district ?? currentPrayerDistrict(),
  );
}

// Prayer-anchored times: "আসরের পরে", "মাগরিবের আগে", "after Isha".
//
// A task can be tied to a prayer instead of a clock time. It is stored as `anchor` = "<prayer>:<when>"
// (e.g. "asr:after"); its dueAt is always the concrete moment for that day in the user's district, so the
// server, the website and the alarms keep working with a plain date-time. Because prayer times move a little every
// day, the app re-derives dueAt for anchored tasks (repeats, district changes) — see AppState._realignAnchored.

import '../l10n/lang.dart';
import 'prayer_times.dart';

enum AnchorWhen { before, at, after }

/// Minutes between the prayer's start and the reminder.
/// "Before": half an hour to get it done before the prayer. "After": time for the prayer itself
/// (Maghrib is short and right at sunset, so a little sooner).
int anchorOffsetMinutes(Prayer p, AnchorWhen w) => switch (w) {
  AnchorWhen.before => -30,
  AnchorWhen.at => 0,
  AnchorWhen.after => p == Prayer.maghrib ? 20 : 30,
};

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

  /// The reminder moment on [day] in [district].
  DateTime timeOn(DateTime day, District district) => prayerTimes(
    day,
    district,
  )[prayer].add(Duration(minutes: anchorOffsetMinutes(prayer, when)));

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
  return a.timeOn(DateTime(d.year, d.month, d.day), district ?? currentPrayerDistrict());
}

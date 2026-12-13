// Per-prayer alarms: the user switches an alarm on for each waqt (Fajr … Isha), optionally a few minutes before it.
// Planning is pure (unit-tested in test/prayer_alarms_test.dart): it uses the same times the Prayer screen shows,
// including the user's own offsets / fixed (jamaat) times, for the next few days.

import 'dart:convert';

import '../l10n/lang.dart';
import 'prayer_anchor.dart';
import 'prayer_times.dart';

/// Notification ids for prayer alarms: above the Ramadan (2.1e9) and weekly-report ranges, below the test alarm
/// (2147483000). One id per (day, prayer): `base + (dayIndex % slots) * 5 + prayer.index`.
const kPrayerAlarmIdBase = 2110000000;
const kPrayerAlarmSlots = 50000; // days, wrapped
const kPrayerAlarmIdEnd = kPrayerAlarmIdBase + kPrayerAlarmSlots * 5;

/// "Remind me before" choices, in minutes (0 = at the time).
const kPrayerLeadOptions = [0, 5, 10, 15];

int prayerAlarmId(DateTime day, Prayer p) {
  final d = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2020)).inDays;
  return kPrayerAlarmIdBase + (d % kPrayerAlarmSlots) * 5 + p.index;
}

/// Which prayers have an alarm, and how long before the prayer it rings. Everything is off by default.
class PrayerAlarmSettings {
  const PrayerAlarmSettings({this.enabled = const {}, this.lead = 0});
  final Set<Prayer> enabled;
  final int lead;

  static const none = PrayerAlarmSettings();

  bool get any => enabled.isNotEmpty;
  bool get all => enabled.length == Prayer.values.length;

  PrayerAlarmSettings toggled(Prayer p, bool on) => PrayerAlarmSettings(
    enabled: on ? {...enabled, p} : ({...enabled}..remove(p)),
    lead: lead,
  );

  PrayerAlarmSettings withAll(bool on) =>
      PrayerAlarmSettings(enabled: on ? {...Prayer.values} : {}, lead: lead);

  PrayerAlarmSettings withLead(int l) =>
      PrayerAlarmSettings(enabled: enabled, lead: l);

  String encode() => jsonEncode({
    'on': [
      for (final p in Prayer.values)
        if (enabled.contains(p)) p.name,
    ],
    'lead': lead,
  });

  static PrayerAlarmSettings decode(String? raw) {
    if (raw == null) return none;
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return none;
      final on = j['on'];
      final l = j['lead'];
      return PrayerAlarmSettings(
        enabled: {
          if (on is List)
            for (final p in Prayer.values)
              if (on.contains(p.name)) p,
        },
        lead: l is num && kPrayerLeadOptions.contains(l.toInt())
            ? l.toInt()
            : 0,
      );
    } catch (_) {
      return none;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PrayerAlarmSettings &&
      other.lead == lead &&
      other.enabled.length == enabled.length &&
      other.enabled.containsAll(enabled);

  @override
  int get hashCode => Object.hash(lead, Object.hashAllUnordered(enabled));
}

/// "Asr", or "Jumu'ah" for Dhuhr on a Friday.
String waqtName(Prayer p, DateTime day) =>
    p == Prayer.dhuhr && day.weekday == DateTime.friday
    ? tr('Jumu’ah', 'জুমা')
    : prayerName(p);

/// "আসরের" / "জুমার" (Bangla, before সময় / আগে).
String waqtGenitive(Prayer p, DateTime day) =>
    p == Prayer.dhuhr && day.weekday == DateTime.friday
    ? 'জুমার'
    : anchorLabel(p, AnchorWhen.at).replaceFirst(' সময়', '');

class PrayerAlarm {
  const PrayerAlarm({
    required this.id,
    required this.at,
    required this.prayer,
    required this.title,
    required this.body,
  });
  final int id;
  final DateTime at;
  final Prayer prayer;
  final String title, body;

  @override
  String toString() => 'PrayerAlarm(${prayer.name} at $at)';
}

/// The alarms to schedule for the next [days] days (today included), soonest first. Past moments are skipped.
List<PrayerAlarm> planPrayerAlarms({
  required DateTime now,
  required District district,
  required PrayerCustom custom,
  required Set<Prayer> enabled,
  int leadMinutes = 0,
  int days = 7,
}) {
  if (enabled.isEmpty) return const [];
  final out = <PrayerAlarm>[];
  final place = isBn ? district.bn : district.en;
  final today = DateTime(now.year, now.month, now.day);
  for (var i = 0; i < days; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    for (final p in Prayer.values) {
      if (!enabled.contains(p)) continue;
      final start = prayerStartFor(day, p, district, custom);
      final at = start.subtract(Duration(minutes: leadMinutes));
      if (!at.isAfter(now)) continue;
      final name = waqtName(p, day);
      out.add(
        PrayerAlarm(
          id: prayerAlarmId(day, p),
          at: at,
          prayer: p,
          title: leadMinutes == 0
              ? tr(
                  '🕌 Time for $name',
                  '🕌 ${waqtGenitive(p, day)} সময় হয়েছে',
                )
              : tr(
                  '🕌 $name in $leadMinutes min',
                  '🕌 ${waqtGenitive(p, day)} আর ${n(leadMinutes)} মিনিট',
                ),
          body: tr(
            '$name at ${prayerTimeLabel(p, start)} · $place',
            '$name ${prayerTimeLabel(p, start)}-এ · $place',
          ),
        ),
      );
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

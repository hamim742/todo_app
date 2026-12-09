// Ramadan mode: which day of Ramadan it is, the Sehri/Iftar countdown, the alarms to schedule and the
// Ramadan goal templates. Pure functions — unit-tested in test/ramadan_test.dart.
//
// The Hijri calendar is Umm al-Qura shifted by the user's adjustment (Settings → Calendar), the same date the
// Today header shows. Because the real start depends on the moon sighting in Bangladesh, every date here is
// labelled "approximate" in the UI and can be corrected with that adjustment.

import '../l10n/lang.dart';
import 'bangla_calendar.dart';
import 'dates.dart';
import 'prayer_times.dart';

/// Show the "Ramadan is coming" card this many days before the first fast.
const kRamadanLeadDays = 10;

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Where [now] sits relative to Ramadan.
class RamadanInfo {
  const RamadanInfo({
    required this.start,
    required this.eid,
    required this.dayNumber,
  });

  /// First fasting day (1 Ramadan), as a calendar date.
  final DateTime start;

  /// Eid ul-Fitr (1 Shawwal), as a calendar date.
  final DateTime eid;

  /// 1…30 while Ramadan is on; 0 before it starts.
  final int dayNumber;

  bool get isOn => dayNumber > 0;
  int get length => eid.difference(start).inDays;

  /// Every fasting day, first to last.
  List<DateTime> get days => [
    for (var i = 0; i < length; i++)
      DateTime(start.year, start.month, start.day + i),
  ];

  /// Calendar days until the first fast (0 once it has started).
  int daysUntil(DateTime now) =>
      isOn ? 0 : _day(start).difference(_day(now)).inDays;
}

(DateTime, int, RamadanInfo)? _cache;

/// The current Ramadan, or the next one (searched up to ~13 months ahead). Memoised per day.
RamadanInfo ramadanInfo(DateTime now, {int adjustDays = 0}) {
  final today = _day(now);
  final c = _cache;
  if (c != null && c.$1 == today && c.$2 == adjustDays) return c.$3;
  final r = _ramadanInfo(today, adjustDays);
  _cache = (today, adjustDays, r);
  return r;
}

RamadanInfo _ramadanInfo(DateTime today, int adjustDays) {
  HijriDate h(DateTime d) => toHijriDate(d, adjustDays: adjustDays);
  final ht = h(today);
  DateTime start;
  if (ht.month == 9) {
    start = DateTime(today.year, today.month, today.day - (ht.day - 1));
  } else {
    var d = today;
    for (var i = 0; i < 400 && !(h(d).month == 9 && h(d).day == 1); i++) {
      d = DateTime(d.year, d.month, d.day + 1);
    }
    start = d;
  }
  var eid = DateTime(start.year, start.month, start.day + 28);
  while (h(eid).month == 9) {
    eid = DateTime(eid.year, eid.month, eid.day + 1);
  }
  return RamadanInfo(
    start: start,
    eid: eid,
    dayNumber: ht.month == 9 ? ht.day : 0,
  );
}

/// Whether the Today card should show: during Ramadan and in the [kRamadanLeadDays] before it.
bool showRamadanCard(DateTime now, {int adjustDays = 0}) {
  final r = ramadanInfo(now, adjustDays: adjustDays);
  return r.isOn || r.daysUntil(now) <= kRamadanLeadDays;
}

enum FastEvent { sehri, iftar }

/// The next Sehri end or Iftar from [now] within Ramadan; null after the last Iftar (Eid).
({FastEvent event, DateTime at, int dayNumber})? nextFastEvent(
  DateTime now,
  RamadanInfo r,
  District district,
) {
  final days = r.days;
  for (var i = 0; i < days.length; i++) {
    final t = fastTimes(days[i], district);
    if (now.isBefore(t.sehri)) {
      return (event: FastEvent.sehri, at: t.sehri, dayNumber: i + 1);
    }
    if (now.isBefore(t.iftar)) {
      return (event: FastEvent.iftar, at: t.iftar, dayNumber: i + 1);
    }
  }
  return null;
}

/// "2 h 15 min" / "২ ঘণ্টা ১৫ মিনিট" (rounded up to the minute, never "0 min" before the moment).
String countdownLabel(Duration left) {
  final mins = (left.inSeconds / 60).ceil().clamp(0, 1 << 30);
  final h = mins ~/ 60, m = mins % 60;
  if (isBn) {
    if (h == 0) return '${n(m)} মিনিট';
    return m == 0 ? '${n(h)} ঘণ্টা' : '${n(h)} ঘণ্টা ${n(m)} মিনিট';
  }
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

// ------------------------------------------------------------------ alarms

/// Notification ids for Ramadan alarms: above the planning range, below the test alarm.
const kRamadanIdBase = 2100000000;

int ramadanNotificationId(DateTime day, FastEvent e) {
  final n = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2020)).inDays;
  return kRamadanIdBase + (n % 50000) * 2 + e.index;
}

/// Lead-time choices (minutes before the moment). The Sehri alarm is a wake-up call, so its choices are longer.
const kSehriLeadOptions = [30, 45, 60, 90];
const kIftarLeadOptions = [0, 5, 10, 15];

class RamadanAlarm {
  const RamadanAlarm({
    required this.id,
    required this.at,
    required this.event,
    required this.title,
    required this.body,
  });
  final int id;
  final DateTime at;
  final FastEvent event;
  final String title, body;

  @override
  String toString() => 'RamadanAlarm(${event.name} at $at)';
}

/// Sehri / Iftar alarms for the next [horizonDays] days of Ramadan. A lead of null means that alarm is off.
List<RamadanAlarm> planRamadanAlarms({
  required DateTime now,
  required RamadanInfo r,
  required District district,
  int? sehriLead,
  int? iftarLead,
  int horizonDays = 7,
}) {
  if (sehriLead == null && iftarLead == null) return const [];
  final out = <RamadanAlarm>[];
  final place = isBn ? district.bn : district.en;
  final last = _day(now).add(Duration(days: horizonDays));
  for (final day in r.days) {
    if (day.isBefore(_day(now)) || day.isAfter(last)) continue;
    final t = fastTimes(day, district);
    if (sehriLead != null) {
      final at = t.sehri.subtract(Duration(minutes: sehriLead));
      if (at.isAfter(now)) {
        out.add(
          RamadanAlarm(
            id: ramadanNotificationId(day, FastEvent.sehri),
            at: at,
            event: FastEvent.sehri,
            title: tr('🌙 Time for Sehri', '🌙 সেহরির সময়'),
            body: tr(
              'Sehri ends at ${timeLabel(t.sehri)} · $place',
              'সেহরি শেষ ${timeLabel(t.sehri)}-এ · $place',
            ),
          ),
        );
      }
    }
    if (iftarLead != null) {
      final at = t.iftar.subtract(Duration(minutes: iftarLead));
      if (at.isAfter(now)) {
        out.add(
          RamadanAlarm(
            id: ramadanNotificationId(day, FastEvent.iftar),
            at: at,
            event: FastEvent.iftar,
            title: iftarLead == 0
                ? tr('🌅 It’s time for Iftar', '🌅 ইফতারের সময় হয়েছে')
                : tr(
                    '🌅 Iftar in $iftarLead min',
                    '🌅 ইফতারের আর ${n(iftarLead)} মিনিট',
                  ),
            body: tr(
              'Iftar at ${timeLabel(t.iftar)} · $place',
              'ইফতার ${timeLabel(t.iftar)}-এ · $place',
            ),
          ),
        );
      }
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

// ------------------------------------------------------------------ goal templates

enum RamadanGoal { quran, eidShopping, zakat }

class TemplateTask {
  const TemplateTask(this.title, this.dueAt, {this.repeat = 'none'});
  final String title;
  final DateTime dueAt;
  final String repeat;
}

class GoalTemplate {
  const GoalTemplate(this.kind, this.title, this.target, this.tasks);
  final RamadanGoal kind;
  final String title;
  final DateTime target;
  final List<TemplateTask> tasks;
}

/// A ready-made goal with its tasks, dated inside [r]. Tasks never start in the past.
GoalTemplate ramadanGoalTemplate(
  RamadanGoal kind,
  RamadanInfo r,
  District district,
  DateTime now,
) {
  DateTime at(DateTime day, int h, [int m = 0]) =>
      DateTime(day.year, day.month, day.day, h, m);
  DateTime notPast(DateTime d) {
    if (d.isAfter(now)) return d;
    final next = DateTime(now.year, now.month, now.day + 1, d.hour, d.minute);
    final lastFast = r.days.last;
    final latest = at(lastFast, d.hour, d.minute);
    return next.isAfter(latest) ? now.add(const Duration(hours: 1)) : next;
  }

  final eve = r.eid.subtract(const Duration(days: 1));
  switch (kind) {
    case RamadanGoal.quran:
      // one juz a day, after Fajr: 40 minutes after Sehri ends on the first day
      final first = isAfterToday(r.start, now) ? r.start : _day(now);
      final s = fastTimes(
        first,
        district,
      ).sehri.add(const Duration(minutes: 40));
      return GoalTemplate(
        kind,
        tr('Finish the Quran this Ramadan', 'রমজানে কুরআন খতম'),
        eve,
        [
          TemplateTask(
            tr('Read the Quran (1 juz)', 'কুরআন পড়া (১ পারা)'),
            notPast(at(first, s.hour, s.minute)),
            repeat: 'daily',
          ),
        ],
      );
    case RamadanGoal.eidShopping:
      return GoalTemplate(kind, tr('Eid shopping', 'ঈদের কেনাকাটা'), eve, [
        TemplateTask(
          tr('Make the Eid shopping list', 'ঈদের কেনাকাটার লিস্ট করা'),
          notPast(at(r.eid.subtract(const Duration(days: 15)), 21, 30)),
        ),
        TemplateTask(
          tr('Clothes for the family', 'পরিবারের জামাকাপড় কেনা'),
          notPast(at(r.eid.subtract(const Duration(days: 10)), 21, 30)),
        ),
        TemplateTask(
          tr(
            'Eid groceries (semai, sugar, spices)',
            'ঈদের বাজার (সেমাই, চিনি, মসলা)',
          ),
          notPast(at(r.eid.subtract(const Duration(days: 2)), 21, 30)),
        ),
      ]);
    case RamadanGoal.zakat:
      return GoalTemplate(kind, tr('Zakat & Fitra', 'জাকাত ও ফিতরা'), eve, [
        TemplateTask(
          tr('Calculate Zakat', 'জাকাতের হিসাব করা'),
          notPast(at(r.start.add(const Duration(days: 9)), 21, 30)),
        ),
        TemplateTask(
          tr('Give Zakat', 'জাকাত দেওয়া'),
          notPast(at(r.eid.subtract(const Duration(days: 7)), 21, 30)),
        ),
        TemplateTask(
          tr('Give Fitra before Eid prayer', 'ঈদের নামাজের আগে ফিতরা দেওয়া'),
          notPast(at(eve, 20)),
        ),
      ]);
  }
}

bool isAfterToday(DateTime d, DateTime now) => _day(d).isAfter(_day(now));

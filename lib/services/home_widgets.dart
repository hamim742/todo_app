// Data for the Android home-screen widgets ("Today's tasks", "Prayer & Ramadan"; see HomeWidgets.kt).
//
// The widgets can't run Dart, so the app sends them ready-made, translated text for TODAY and TOMORROW each time
// it re-syncs its alarms. The native side picks the day for the current date and marks the next prayer itself,
// so the widgets stay right overnight even if the app isn't opened.

import 'dart:convert';

import '../l10n/lang.dart';
import '../models/models.dart';
import '../utils/dates.dart';
import '../utils/prayer_anchor.dart';
import '../utils/prayer_times.dart';
import '../utils/ramadan.dart';
import 'device_platform.dart';

/// Task rows a widget has room for.
const kWidgetTaskRows = 5;

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The widget data (pure — unit-tested). [ramadanOn] = the user's Ramadan setting.
Map<String, dynamic> buildWidgetData({
  required DateTime now,
  required List<Task> tasks,
  required District district,
  required int hijriAdjust,
  required bool ramadanOn,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final place = isBn ? district.bn : district.en;
  final days = <String, dynamic>{};
  for (var offset = 0; offset < 2; offset++) {
    final day = DateTime(today.year, today.month, today.day + offset);
    final onDay = tasks.where((t) => _sameDay(t.dueAt, day)).toList();
    final pending = onDay.where((t) => !t.completed).toList()
      ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
    final done = onDay.length - pending.length;
    final extra = pending.length - kWidgetTaskRows;

    final r = ramadanInfo(day, adjustDays: hijriAdjust);
    final fasting = ramadanOn && r.isOn;
    final List<Map<String, dynamic>> prayers;
    String prayerTitle;
    if (fasting) {
      final t = fastTimes(day, district);
      prayerTitle = tr(
        'Ramadan ${r.dayNumber} · $place',
        'রমজান ${n(r.dayNumber)} · $place',
      );
      prayers = [
        _row(tr('Sehri ends', 'সেহরি শেষ'), t.sehri, timeLabel(t.sehri)),
        _row(tr('Iftar', 'ইফতার'), t.iftar, iftarTimeLabel(t.iftar)),
      ];
    } else {
      prayerTitle = tr('Prayer times · $place', 'নামাজের সময় · $place');
      prayers = [
        for (final p in Prayer.values)
          _row(
            prayerName(p),
            prayerStartFor(day, p, district),
            prayerTimeLabel(p, prayerStartFor(day, p, district)),
          ),
      ];
    }

    days[_key(day)] = {
      'header': '${tr('Today', 'আজ')} · ${shortDate(day)}',
      'progress': onDay.isEmpty
          ? tr('Nothing planned', 'কোনো কাজ রাখা নেই')
          : tr(
              '$done of ${onDay.length} done',
              '${n(onDay.length)}টির মধ্যে ${n(done)}টি শেষ',
            ),
      'empty': onDay.isEmpty
          ? tr('Tap “+ New” to add a task', '“+ নতুন” চেপে কাজ যোগ করুন')
          : tr('All done for today 🎉', 'আজকের সব কাজ শেষ 🎉'),
      'more': extra > 0 ? tr('+$extra more', 'আরও ${n(extra)}টি') : '',
      'tasks': [
        for (final t in pending.take(kWidgetTaskRows))
          {
            'time': PrayerAnchor.parse(t.anchor)?.label ?? timeLabel(t.dueAt),
            'title': t.title,
            'at': t.dueAt.millisecondsSinceEpoch,
          },
      ],
      'prayerTitle': prayerTitle,
      'prayers': prayers,
    };
  }
  return {
    'add': tr('+ New', '+ নতুন'),
    'nextPrefix': tr('Next: ', 'পরের: '),
    'tomorrowPrefix': tr('tomorrow ', 'আগামীকাল '),
    'days': days,
  };
}

Map<String, dynamic> _row(String label, DateTime at, String time) => {
  'label': label,
  'time': time,
  'at': at.millisecondsSinceEpoch,
};

String? _lastSent;

/// Sends the data to the widgets (Android; a no-op elsewhere). Skips identical data.
Future<void> pushWidgetData(Map<String, dynamic> data) async {
  final json = jsonEncode(data);
  if (json == _lastSent) return;
  _lastSent = json;
  await DevicePlatform.instance.updateWidgets(json);
}

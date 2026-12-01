import 'package:intl/intl.dart';

import '../l10n/lang.dart';
import '../utils/bangla_format.dart';

/// shared_preferences key of the cached planning settings (JSON).
const kPlanningKey = 'planning';

/// Window lengths the user can pick (minutes after the start time).
const planningWindowOptions = <int>[15, 30, 45, 60];

/// The daily "plan tomorrow" reminder, synced through `PATCH /user/me` as
/// `{ enabled, time: "HH:mm", windowMinutes }`. Times are local wall-clock.
class PlanningSettings {
  const PlanningSettings({
    this.enabled = false,
    this.hour = 21,
    this.minute = 0,
    this.windowMinutes = 30,
  });

  final bool enabled;
  final int hour, minute;
  final int windowMinutes;

  /// Off, 9:00 PM, 30 minutes — what a user who never touched the setting has.
  static const defaults = PlanningSettings();

  int get startMinutes => hour * 60 + minute;

  /// "21:00"
  String get time =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  PlanningSettings copyWith({
    bool? enabled,
    int? hour,
    int? minute,
    int? windowMinutes,
  }) => PlanningSettings(
    enabled: enabled ?? this.enabled,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    windowMinutes: windowMinutes ?? this.windowMinutes,
  );

  /// The start of the window on the calendar day of [day].
  DateTime startOn(DateTime day) =>
      DateTime(day.year, day.month, day.day, hour, minute);

  /// The end of the window (may run past midnight).
  DateTime endOn(DateTime day) =>
      startOn(day).add(Duration(minutes: windowMinutes));

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'time': time,
    'windowMinutes': windowMinutes,
  };

  /// Tolerant: anything malformed falls back to the default for that field; null/garbage gives [defaults].
  factory PlanningSettings.fromJson(Object? j) {
    if (j is! Map) return defaults;
    var h = defaults.hour, m = defaults.minute;
    final t = j['time'];
    if (t is String) {
      final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(t);
      if (match != null) {
        h = int.parse(match.group(1)!);
        m = int.parse(match.group(2)!);
      }
    }
    final w = j['windowMinutes'];
    return PlanningSettings(
      enabled: j['enabled'] == true,
      hour: h,
      minute: m,
      windowMinutes: w is num && planningWindowOptions.contains(w.toInt())
          ? w.toInt()
          : defaults.windowMinutes,
    );
  }

  /// "9:00 – 9:30 PM" (same period shared) or "11:45 PM – 12:15 AM".
  String get rangeLabel {
    final a = DateTime(2000, 1, 1, hour, minute);
    final b = a.add(Duration(minutes: windowMinutes));
    final samePeriod = (a.hour < 12) == (b.hour < 12) && a.day == b.day;
    if (isBn) return '${banglaTime(a)} – ${banglaTime(b)}';
    final hm = DateFormat('h:mm');
    final full = DateFormat('h:mm a');
    return samePeriod
        ? '${hm.format(a)} – ${full.format(b)}'
        : '${full.format(a)} – ${full.format(b)}';
  }

  /// "Every day 9:00 – 9:30 PM"
  String get summary => tr('Every day $rangeLabel', 'প্রতিদিন $rangeLabel');

  @override
  bool operator ==(Object other) =>
      other is PlanningSettings &&
      other.enabled == enabled &&
      other.hour == hour &&
      other.minute == minute &&
      other.windowMinutes == windowMinutes;

  @override
  int get hashCode => Object.hash(enabled, hour, minute, windowMinutes);
}

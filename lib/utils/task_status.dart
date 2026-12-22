import '../models/models.dart';

/// "Missed" as the screens should show it: not done, the time has passed, and NOT snoozed into the
/// future. (`Task.isMissed` in models.dart ignores a pending snooze; this is the one place that fixes it.)
extension TaskStatus on Task {
  bool missedAt(DateTime now) =>
      !completed && dueAt.isBefore(now) && !isSnoozed(now);

  bool get isMissedNow => missedAt(DateTime.now());
}

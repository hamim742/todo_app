// The Today banner "ঠিক সময়ে বাজাতে অনুমতি দিন": Android 13+ no longer pre-grants SCHEDULE_EXACT_ALARM to new
// installs (the app does not use USE_EXACT_ALARM), so until the user allows it every alarm is scheduled inexactly
// and may ring several minutes late. The banner asks for it — only when it matters.

/// How long a closed banner stays away. It comes back afterwards, because late alarms are the app's worst failure.
const exactBannerSnooze = Duration(days: 7);

/// Whether Today shows the banner.
/// [exactAllowed] is what the OS reports (null: unknown / not Android → never shown);
/// [hasReminder]: at least one alarm would ring (a pending task reminder or a prayer alarm);
/// [dismissedAt]: when the user last closed the banner.
bool shouldShowExactAlarmBanner({
  required bool? exactAllowed,
  required bool hasReminder,
  required DateTime? dismissedAt,
  required DateTime now,
}) {
  if (exactAllowed != false || !hasReminder) return false;
  if (dismissedAt != null && now.difference(dismissedAt) < exactBannerSnooze) {
    return false;
  }
  return true;
}

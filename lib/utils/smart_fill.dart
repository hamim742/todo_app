import 'dates.dart';
import 'prayer_anchor.dart';
import 'voice_parser.dart';
import '../l10n/lang.dart';

/// What typing (or dictating with the keyboard's microphone) into the title could fill in.
class SmartFillSuggestion {
  const SmartFillSuggestion({
    required this.source,
    required this.parsed,
    required this.summary,
    required this.titleEmpty,
  });

  /// The exact text this was computed for — a dismissed suggestion stays hidden for the same text.
  final String source;
  final ParsedVoice parsed;

  /// "Tomorrow · 5:00 PM · Repeats daily" — shown on the chip.
  final String summary;

  /// The text held only date/time words, so nothing is left for the title.
  final bool titleEmpty;
}

/// "Tomorrow · 5:00 PM · Repeats daily · Reminder 30 min before · High priority" (pure).
String smartFillSummary(ParsedVoice p, DateTime now) {
  final parts = <String>[
    if (p.dueAt != null) dueLabel(p.dueAt!, now),
    if (PrayerAnchor.parse(p.anchor) case final a?) a.label,
    if (p.repeat != null && p.repeat != 'none')
      tr('Repeats ${p.repeat}', switch (p.repeat) {
        'daily' => 'প্রতিদিন',
        'weekly' => 'প্রতি সপ্তাহে',
        'monthly' => 'প্রতি মাসে',
        'yearly' => 'প্রতি বছর',
        _ => 'রিপিট',
      }),
    if (p.remindBefore != null)
      tr(
        'Reminder ${_remind(p.remindBefore!)}',
        'রিমাইন্ডার ${_remind(p.remindBefore!)}',
      ),
    if (p.priority == 'high') tr('High priority', 'বেশি গুরুত্ব'),
  ];
  return parts.join(' · ');
}

String _remind(int m) {
  if (isBn) {
    if (m == 0) return 'কাজের সময়েই';
    if (m % 1440 == 0) return '${n(m ~/ 1440)} দিন আগে';
    if (m % 60 == 0) return '${n(m ~/ 60)} ঘণ্টা আগে';
    return '${n(m)} মিনিট আগে';
  }
  if (m == 0) return 'at the time';
  if (m % 1440 == 0) return '${m ~/ 1440} day before';
  if (m % 60 == 0) return m == 60 ? '1 hour before' : '${m ~/ 60} hours before';
  return '$m min before';
}

/// Looks for a date / time / repeat / reminder / priority in [text]. Null for plain text with nothing detected —
/// the form then shows nothing. Never applies anything by itself.
SmartFillSuggestion? smartFillFor(String text, {DateTime? now}) {
  final raw = text.trim();
  if (raw.length < 3) return null;
  final at = now ?? DateTime.now();
  final p = parseVoiceTask(raw, now: at);
  if (!p.hasDetails) return null;
  final titleEmpty =
      p.title.toLowerCase() ==
      raw.toLowerCase(); // the parser fell back to the whole text
  return SmartFillSuggestion(
    source: raw,
    parsed: p,
    summary: smartFillSummary(p, at),
    titleEmpty: titleEmpty,
  );
}

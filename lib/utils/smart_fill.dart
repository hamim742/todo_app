import 'dates.dart';
import 'voice_parser.dart';

/// What typing (or dictating with the keyboard's microphone) into the title could fill in.
class SmartFillSuggestion {
  const SmartFillSuggestion({required this.source, required this.parsed, required this.summary, required this.titleEmpty});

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
    if (p.repeat != null && p.repeat != 'none') 'Repeats ${p.repeat}',
    if (p.remindBefore != null) 'Reminder ${_remind(p.remindBefore!)}',
    if (p.priority == 'high') 'High priority',
  ];
  return parts.join(' · ');
}

String _remind(int m) {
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
  final titleEmpty = p.title.toLowerCase() == raw.toLowerCase(); // the parser fell back to the whole text
  return SmartFillSuggestion(source: raw, parsed: p, summary: smartFillSummary(p, at), titleEmpty: titleEmpty);
}

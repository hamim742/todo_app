// How Gochano Life writes times and dates in Bangla (shared/bangla-format-fixtures.json — the web does the same).
// Pure functions: no language checks here; callers decide (see utils/dates.dart).

import '../l10n/lang.dart' show bnDigits;

const banglaWeekdays = [
  'রবিবার',
  'সোমবার',
  'মঙ্গলবার',
  'বুধবার',
  'বৃহস্পতিবার',
  'শুক্রবার',
  'শনিবার',
];
const banglaMonths = [
  'জানুয়ারি',
  'ফেব্রুয়ারি',
  'মার্চ',
  'এপ্রিল',
  'মে',
  'জুন',
  'জুলাই',
  'আগস্ট',
  'সেপ্টেম্বর',
  'অক্টোবর',
  'নভেম্বর',
  'ডিসেম্বর',
];

/// Part of the day for an hour (0–23): 0–3 রাত, 4–5 ভোর, 6–11 সকাল, 12–14 দুপুর, 15–17 বিকাল, 18–19 সন্ধ্যা, 20–23 রাত.
String banglaDayPart(int hour) {
  if (hour < 4) return 'রাত';
  if (hour < 6) return 'ভোর';
  if (hour < 12) return 'সকাল';
  if (hour < 15) return 'দুপুর';
  if (hour < 18) return 'বিকাল';
  if (hour < 20) return 'সন্ধ্যা';
  return 'রাত';
}

/// "বিকাল ৫:০০" — 12-hour clock with the part of the day instead of AM/PM.
String banglaTime(DateTime d) {
  final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${banglaDayPart(d.hour)} ${bnDigits('$h12:${d.minute.toString().padLeft(2, '0')}')}';
}

/// "শুক্রবার, ৪ ডিসেম্বর"
String banglaDate(DateTime d) =>
    '${banglaWeekdays[d.weekday % 7]}, ${bnDigits('${d.day}')} ${banglaMonths[d.month - 1]}';

/// "৪ ডিসেম্বর ২০২৬"
String banglaDateWithYear(DateTime d) =>
    '${bnDigits('${d.day}')} ${banglaMonths[d.month - 1]} ${bnDigits('${d.year}')}';

/// আজ / আগামীকাল / গতকাল, otherwise `<weekday>, <day> <month>`.
String banglaDayLabel(DateTime d, DateTime now) {
  final diff = DateTime.utc(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (diff) {
    0 => 'আজ',
    1 => 'আগামীকাল',
    -1 => 'গতকাল',
    _ => banglaDate(d),
  };
}

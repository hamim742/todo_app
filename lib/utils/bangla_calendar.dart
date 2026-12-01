// বঙ্গাব্দ (Bangladesh, revised 2019) and an approximate হিজরি date for the Today header.
// Bangla calendar rules (shared/bangla-date-fixtures.json): the year starts on 14 April; বৈশাখ–আশ্বিন have 31 days,
// কার্তিক–মাঘ 30, ফাল্গুন 29 (30 when the Gregorian year containing that ফাল্গুন is a leap year), চৈত্র 30;
// Bangla year = Gregorian year − 593 on/after 14 April, otherwise − 594.

import 'package:hijri/hijri_calendar.dart';

import '../l10n/lang.dart' show bnDigits;

const banglaCalendarMonths = [
  'বৈশাখ',
  'জ্যৈষ্ঠ',
  'আষাঢ়',
  'শ্রাবণ',
  'ভাদ্র',
  'আশ্বিন',
  'কার্তিক',
  'অগ্রহায়ণ',
  'পৌষ',
  'মাঘ',
  'ফাল্গুন',
  'চৈত্র',
];
const banglaCalendarMonthsLatin = [
  'Boishakh',
  'Joishtho',
  'Asharh',
  'Srabon',
  'Bhadro',
  'Ashwin',
  'Kartik',
  'Ogrohayon',
  'Poush',
  'Magh',
  'Falgun',
  'Choitro',
];

class BanglaDate {
  const BanglaDate(this.day, this.month, this.year);
  final int day; // 1-based
  final int month; // 0-based index into the month lists
  final int year;

  /// "১৬ অগ্রহায়ণ ১৪৩৩"
  String get bangla =>
      '${bnDigits('$day')} ${banglaCalendarMonths[month]} ${bnDigits('$year')}';

  /// "16 Ogrohayon 1433"
  String get latin => '$day ${banglaCalendarMonthsLatin[month]} $year';
}

bool _isLeap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

BanglaDate toBanglaDate(DateTime date) {
  final d = DateTime.utc(date.year, date.month, date.day);
  final startYear = (date.month > 4 || (date.month == 4 && date.day >= 14))
      ? date.year
      : date.year - 1;
  var offset = d.difference(DateTime.utc(startYear, 4, 14)).inDays;
  final lengths = [
    31,
    31,
    31,
    31,
    31,
    31,
    30,
    30,
    30,
    30,
    _isLeap(startYear + 1) ? 30 : 29,
    30,
  ];
  var m = 0;
  while (offset >= lengths[m]) {
    offset -= lengths[m];
    m++;
  }
  return BanglaDate(offset + 1, m, startYear - 593);
}

const hijriMonthsBangla = [
  'মুহাররম',
  'সফর',
  'রবিউল আউয়াল',
  'রবিউস সানি',
  'জমাদিউল আউয়াল',
  'জমাদিউস সানি',
  'রজব',
  'শাবান',
  'রমজান',
  'শাওয়াল',
  'জিলকদ',
  'জিলহজ',
];
const hijriMonthsLatin = [
  'Muharram',
  'Safar',
  'Rabi al-Awwal',
  'Rabi al-Thani',
  'Jumada al-Ula',
  'Jumada al-Akhirah',
  'Rajab',
  "Sha'ban",
  'Ramadan',
  'Shawwal',
  "Dhu al-Qadah",
  'Dhu al-Hijjah',
];

class HijriDate {
  const HijriDate(this.day, this.month, this.year);
  final int day;
  final int month; // 1..12
  final int year;
  String get bangla =>
      '${bnDigits('$day')} ${hijriMonthsBangla[month - 1]} ${bnDigits('$year')}';
  String get latin => '$day ${hijriMonthsLatin[month - 1]} $year';
}

/// Umm al-Qura date shifted by [adjustDays] (Bangladesh usually starts months a day later than Saudi Arabia).
/// Shown as approximate: the real date depends on the local moon sighting.
HijriDate toHijriDate(DateTime date, {int adjustDays = 0}) {
  final h = HijriCalendar.fromDate(
    DateTime(date.year, date.month, date.day).add(Duration(days: adjustDays)),
  );
  return HijriDate(h.hDay, h.hMonth, h.hYear);
}

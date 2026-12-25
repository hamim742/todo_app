// How notes show their times (the web app does the same).
import 'package:intl/intl.dart';

import '../l10n/lang.dart';
import '../models/note.dart';
import 'bangla_format.dart';
import 'dates.dart';
import 'expenses.dart' show monthLabel;

/// The notes screens' clock; tests pin it.
DateTime Function() notesClock = DateTime.now;

const _bnMonthsShort = [
  'জানু',
  'ফেব্রু',
  'মার্চ',
  'এপ্রিল',
  'মে',
  'জুন',
  'জুলাই',
  'আগস্ট',
  'সেপ্টে',
  'অক্টো',
  'নভে',
  'ডিসে',
];

/// "এইমাত্র" · "৫ মিনিট আগে" · "আজ · সন্ধ্যা ৭:০৪" · "গতকাল · সকাল ৯:১০" · "২৩ ডিসে · রাত ১১:০৪" · "২৩ ডিসে ২০২৫"
/// ("Just now" · "5 min ago" · "Today · 7:04 PM" · "Yesterday · 9:10 AM" · "Dec 23 · 11:04 PM" · "Dec 23, 2025").
String noteRelativeTime(DateTime d, DateTime now) {
  final ago = now.difference(d);
  if (ago.inSeconds < 60) return tr('Just now', 'এইমাত্র');
  if (ago.inMinutes < 60) {
    return tr('${ago.inMinutes} min ago', '${n(ago.inMinutes)} মিনিট আগে');
  }
  final days = dayDiff(d, now);
  if (days == 0) return '${tr('Today', 'আজ')} · ${timeLabel(d)}';
  if (days == -1) return '${tr('Yesterday', 'গতকাল')} · ${timeLabel(d)}';
  if (d.year == now.year) {
    return isBn
        ? '${bnDigits('${d.day}')} ${_bnMonthsShort[d.month - 1]} · ${banglaTime(d)}'
        : '${DateFormat('MMM d').format(d)} · ${DateFormat('h:mm a').format(d)}';
  }
  return isBn
      ? '${bnDigits('${d.day}')} ${_bnMonthsShort[d.month - 1]} ${bnDigits('${d.year}')}'
      : DateFormat('MMM d, y').format(d);
}

/// "বুধবার, ২৫ ডিসেম্বর ২০২৬ · সন্ধ্যা ৭:০৪" / "Wednesday, December 25, 2026 · 7:04 PM".
String noteFullTime(DateTime d) => isBn
    ? '${banglaWeekdays[d.weekday % 7]}, ${banglaDateWithYear(d)} · ${banglaTime(d)}'
    : '${DateFormat('EEEE, MMMM d, y').format(d)} · ${DateFormat('h:mm a').format(d)}';

/// One section of the notes list.
class NoteSection {
  NoteSection(this.key, this.label, this.notes);
  final String key;
  final String label;
  final List<Note> notes;
}

/// Pinned first; then (by date) Today · Yesterday · This week · This month · one section per older month, or
/// (by title) one "All notes" section. [notes] must already be sorted with [sortNotesBy].
List<NoteSection> groupNotes(List<Note> notes, NoteSort sort, DateTime now) {
  final out = <NoteSection>[];
  final pinned = [
    for (final x in notes)
      if (x.pinned) x,
  ];
  if (pinned.isNotEmpty) {
    out.add(NoteSection('pinned', tr('Pinned', 'পিন করা'), pinned));
  }
  final rest = [
    for (final x in notes)
      if (!x.pinned) x,
  ];
  if (rest.isEmpty) return out;
  if (sort == NoteSort.title) {
    out.add(NoteSection('all', tr('All notes', 'সব নোট'), rest));
    return out;
  }
  for (final x in rest) {
    final d = noteSortDate(x, sort);
    final days = dayDiff(d, now);
    final (key, label) = days >= 0
        ? ('today', tr('Today', 'আজ'))
        : days == -1
        ? ('yesterday', tr('Yesterday', 'গতকাল'))
        : days >= -6
        ? ('week', tr('This week', 'এই সপ্তাহ'))
        : (d.year == now.year && d.month == now.month)
        ? ('month', tr('This month', 'এই মাস'))
        : ('m-${d.year}-${d.month}', monthLabel(d.year, d.month));
    if (out.isNotEmpty && out.last.key == key) {
      out.last.notes.add(x);
    } else {
      out.add(NoteSection(key, label, [x]));
    }
  }
  return out;
}

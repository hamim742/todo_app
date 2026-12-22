import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart' show Color, IconData, Icons;

import '../l10n/lang.dart';
import 'bangla_format.dart';

/// Household money tracker ("হিসাব"): the weekly bazar, the month's rent, bills and other costs. Whole taka only.
/// Same categories and rules as the website and the server.
enum ExpenseCategory {
  bazar,
  rent,
  utilities,
  internet,
  transport,
  food,
  other,
}

extension ExpenseCategoryInfo on ExpenseCategory {
  String get label => switch (this) {
    ExpenseCategory.bazar => tr('Bazar', 'বাজার'),
    ExpenseCategory.rent => tr('House rent', 'বাসা ভাড়া'),
    ExpenseCategory.utilities => tr(
      'Electricity, gas & water',
      'বিদ্যুৎ-গ্যাস-পানি',
    ),
    ExpenseCategory.internet => tr('Internet & mobile', 'ইন্টারনেট ও মোবাইল'),
    ExpenseCategory.transport => tr('Transport', 'যাতায়াত'),
    ExpenseCategory.food => tr('Eating out', 'বাইরে খাওয়া'),
    ExpenseCategory.other => tr('Other', 'অন্যান্য'),
  };

  IconData get icon => switch (this) {
    ExpenseCategory.bazar => Icons.shopping_basket_rounded,
    ExpenseCategory.rent => Icons.home_rounded,
    ExpenseCategory.utilities => Icons.bolt_rounded,
    ExpenseCategory.internet => Icons.wifi_rounded,
    ExpenseCategory.transport => Icons.directions_bus_rounded,
    ExpenseCategory.food => Icons.restaurant_rounded,
    ExpenseCategory.other => Icons.receipt_long_rounded,
  };

  /// A tint for the icon and the breakdown bar (no green: it is not part of the app palette).
  Color get color => switch (this) {
    ExpenseCategory.bazar => const Color(0xFFD9730D),
    ExpenseCategory.rent => const Color(0xFF2E6FD8),
    ExpenseCategory.utilities => const Color(0xFFC9A100),
    ExpenseCategory.internet => const Color(0xFF7C4DDB),
    ExpenseCategory.transport => const Color(0xFF0E8FB5),
    ExpenseCategory.food => const Color(0xFFD6457A),
    ExpenseCategory.other => const Color(0xFF6B7C93),
  };
}

const maxExpenseAmount = 10000000; // one crore taka: anything above is a typo

class Expense {
  const Expense({
    required this.id,
    required this.amount,
    required this.category,
    required this.spentOn,
    this.note,
  });
  final String id;
  final int amount;
  final ExpenseCategory category;
  final String? note;

  /// Local time.
  final DateTime spentOn;

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
    id: j['id'] as String,
    amount: (j['amount'] as num).toInt(),
    category: ExpenseCategory.values.firstWhere(
      (c) => c.name == j['category'],
      orElse: () => ExpenseCategory.other,
    ),
    note: (j['note'] as String?)?.trim().isEmpty ?? true
        ? null
        : j['note'] as String,
    spentOn: DateTime.parse(j['spentOn'] as String).toLocal(),
  );
}

/// Bangladeshi digit grouping: 1,25,000.
String groupDigits(int n) {
  final s = n.abs().toString();
  if (s.length <= 3) return s;
  final head = s.substring(0, s.length - 3);
  final grouped = head.replaceAllMapped(
    RegExp(r'\B(?=(\d{2})+(?!\d))'),
    (_) => ',',
  );
  return '$grouped,${s.substring(s.length - 3)}';
}

/// ৳১,২৫০ / ৳1,250
String formatTaka(int n) => '৳${nums('${n < 0 ? '-' : ''}${groupDigits(n)}')}';

const _bnToLatin = {
  '০': '0',
  '১': '1',
  '২': '2',
  '৩': '3',
  '৪': '4',
  '৫': '5',
  '৬': '6',
  '৭': '7',
  '৮': '8',
  '৯': '9',
};

/// Amount fields: digits only (English or Bangla) — no ".", "-" or spaces.
final amountDigitsOnly = FilteringTextInputFormatter.allow(RegExp('[0-9০-৯]'));

/// "১,২৫০" / "1250" / " 1 250 " → 1250. Whole taka only; null when it isn't a positive amount in range.
int? parseAmount(String raw) {
  final s = raw
      .split('')
      .map((c) => _bnToLatin[c] ?? c)
      .join()
      .replaceAll(RegExp(r'[,\s৳]'), '');
  if (!RegExp(r'^\d+$').hasMatch(s)) return null;
  final v = int.tryParse(s);
  return (v != null && v >= 1 && v <= maxExpenseAmount) ? v : null;
}

/// A month as [from inclusive, to exclusive) in local time.
(DateTime, DateTime) monthRange(int year, int month) =>
    (DateTime(year, month, 1), DateTime(year, month + 1, 1));

String monthLabel(int year, int month) => isBn
    ? '${banglaMonths[month - 1]} ${bnDigits('$year')}'
    : '${const ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][month - 1]} $year';

class ExpenseSummary {
  const ExpenseSummary(this.total, this.count, this.byCategory);
  final int total, count;
  final Map<ExpenseCategory, ({int amount, int count})> byCategory;
  ({int amount, int count}) of(ExpenseCategory c) =>
      byCategory[c] ?? (amount: 0, count: 0);
}

ExpenseSummary summarize(List<Expense> items) {
  final amount = {for (final c in ExpenseCategory.values) c: 0};
  final count = {for (final c in ExpenseCategory.values) c: 0};
  var total = 0;
  for (final e in items) {
    total += e.amount;
    amount[e.category] = amount[e.category]! + e.amount;
    count[e.category] = count[e.category]! + 1;
  }
  return ExpenseSummary(total, items.length, {
    for (final c in ExpenseCategory.values)
      c: (amount: amount[c]!, count: count[c]!),
  });
}

class ExpenseDay {
  ExpenseDay(this.date) : items = [];
  final DateTime date; // date only
  final List<Expense> items;
  int get total => items.fold(0, (s, e) => s + e.amount);
}

/// Groups (already newest-first) expenses by local day.
List<ExpenseDay> groupByDay(List<Expense> items) {
  final days = <ExpenseDay>[];
  for (final e in items) {
    final d = DateTime(e.spentOn.year, e.spentOn.month, e.spentOn.day);
    if (days.isEmpty || days.last.date != d) days.add(ExpenseDay(d));
    days.last.items.add(e);
  }
  return days;
}

/// The instant to store for a picked day: "now" when it is today (keeps the order inside the day), else local noon.
DateTime instantForDay(DateTime picked, DateTime now) {
  final same =
      picked.year == now.year &&
      picked.month == now.month &&
      picked.day == now.day;
  return same ? now : DateTime(picked.year, picked.month, picked.day, 12);
}

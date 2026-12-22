import 'package:material_ui/material_ui.dart'
    show Color, IconData, Icons, ValueNotifier;

import '../l10n/lang.dart';
import '../theme.dart';
import 'expenses.dart';

/// Lending / borrowing ledger ("ধার-দেনা"): who I lent to, who I borrowed from, and repayments. Whole taka only.
/// lent = I gave them money; borrowed = I took money; received = they paid me back; paid = I paid them back.
enum LedgerKind { lent, borrowed, received, paid }

extension LedgerKindInfo on LedgerKind {
  /// Plain wording for the choice in the entry sheet.
  String get label => switch (this) {
    LedgerKind.lent => tr('I gave', 'আমি দিলাম'),
    LedgerKind.borrowed => tr('I took', 'আমি নিলাম'),
    LedgerKind.received => tr('Got back', 'ফেরত পেলাম'),
    LedgerKind.paid => tr('Paid back', 'ফেরত দিলাম'),
  };

  IconData get icon => switch (this) {
    LedgerKind.lent => Icons.north_east_rounded,
    LedgerKind.borrowed => Icons.south_west_rounded,
    LedgerKind.received => Icons.keyboard_return_rounded,
    LedgerKind.paid => Icons.reply_rounded,
  };

  /// A tint from the app palette (no green).
  Color get color => switch (this) {
    LedgerKind.lent => AppColors.blue,
    LedgerKind.borrowed => AppColors.amberDeep,
    LedgerKind.received => AppColors.skyDeep,
    LedgerKind.paid => AppColors.navy,
  };

  /// How the entry moves the balance (positive = they owe me more).
  int get sign => switch (this) {
    LedgerKind.lent || LedgerKind.paid => 1,
    LedgerKind.borrowed || LedgerKind.received => -1,
  };
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.person,
    required this.kind,
    required this.amount,
    required this.on,
    this.note,
  });
  final String id, person;
  final LedgerKind kind;
  final int amount;
  final String? note;

  /// Local time.
  final DateTime on;

  int get signed => kind.sign * amount;

  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
    id: j['id'] as String,
    person: (j['person'] as String).trim(),
    kind: LedgerKind.values.firstWhere(
      (k) => k.name == j['kind'],
      orElse: () => LedgerKind.lent,
    ),
    amount: (j['amount'] as num).toInt(),
    note: (j['note'] as String?)?.trim().isEmpty ?? true
        ? null
        : j['note'] as String,
    on: DateTime.parse(j['on'] as String).toLocal(),
  );
}

/// The key people are grouped by: trimmed, case-insensitive.
String personKey(String name) => name.trim().toLowerCase();

class LedgerPerson {
  LedgerPerson(this.name) : entries = [];

  /// The latest spelling.
  final String name;

  /// Newest first.
  final List<LedgerEntry> entries;
  String get key => personKey(name);

  /// Positive: they owe me. Negative: I owe them.
  int get balance => entries.fold(0, (s, e) => s + e.signed);
  bool get settled => balance == 0;
}

/// Groups entries by person (case-insensitive), spelling from the latest entry, newest entries first.
/// People are sorted by the largest absolute balance; settled people come last, most recently active first.
List<LedgerPerson> groupPeople(List<LedgerEntry> items) {
  final sorted = [...items]..sort((a, b) => b.on.compareTo(a.on));
  final byKey = <String, LedgerPerson>{};
  for (final e in sorted) {
    byKey
        .putIfAbsent(personKey(e.person), () => LedgerPerson(e.person.trim()))
        .entries
        .add(e);
  }
  final people = byKey.values.toList();
  final order = {for (var i = 0; i < people.length; i++) people[i].key: i};
  people.sort((a, b) {
    final c = b.balance.abs().compareTo(a.balance.abs());
    return c != 0 ? c : order[a.key]!.compareTo(order[b.key]!);
  });
  return people;
}

class LedgerTotals {
  const LedgerTotals(this.toGet, this.toOwe);

  /// Sum of positive balances (I will get).
  final int toGet;

  /// Sum of negative balances, as a positive number (I owe).
  final int toOwe;
  static const zero = LedgerTotals(0, 0);
}

LedgerTotals ledgerTotals(List<LedgerPerson> people) {
  var get = 0, owe = 0;
  for (final p in people) {
    final b = p.balance;
    if (b > 0) get += b;
    if (b < 0) owe += -b;
  }
  return LedgerTotals(get, owe);
}

/// Where the Today card reads its totals (null until the ledger was loaded once).
final ledgerTotalsNotifier = ValueNotifier<LedgerTotals?>(null);

/// The entry to prefill for "settle up": they pay me back what is left, or I pay back what I owe. Null when settled.
({LedgerKind kind, int amount})? settleUp(int balance) {
  if (balance == 0) return null;
  return balance > 0
      ? (kind: LedgerKind.received, amount: balance)
      : (kind: LedgerKind.paid, amount: -balance);
}

String _taka(int v) =>
    tr('${groupDigits(v)} taka', '${nums(groupDigits(v))} টাকা');

/// "Rahim will pay you 3,000 taka" / "You owe Karim 300 taka".
String balanceSentence(String name, int balance) {
  if (balance > 0) {
    return tr(
      '$name will pay you ${_taka(balance)}',
      '$name আপনাকে ${_taka(balance)} দেবে',
    );
  }
  if (balance < 0) {
    return tr(
      'You owe $name ${_taka(-balance)}',
      'আপনি ${bnObject(name)} ${_taka(-balance)} দেবেন',
    );
  }
  return tr(
    'All settled with $name',
    '${bnPossessive(name)} সাথে হিসাব মিটে গেছে',
  );
}

/// A polite message to send to someone who owes me [owed] taka.
String reminderMessage(String name, int owed) => tr(
  'Hello $name, a gentle reminder that you owe me ${_taka(owed)}. Please send it when it is convenient. Thank you!',
  'আসসালামু আলাইকুম, আপনার কাছে আমার ${_taka(owed)} পাওনা আছে। সুবিধামতো সময়ে ফেরত দিলে উপকৃত হব। ধন্যবাদ।',
);

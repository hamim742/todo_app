import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../services/expense_api.dart';
import '../theme.dart';
import '../utils/bangla_format.dart';
import '../utils/expenses.dart';
import '../widgets/app_dialog.dart';
import '../widgets/common.dart';
import '../widgets/draft_guard.dart';

void openExpenses(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const ExpensesScreen()));

String _dayLabel(DateTime d, DateTime now) {
  if (isBn) return banglaDayLabel(d, now);
  final diff = DateTime.utc(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == -1) return 'Yesterday';
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const mo = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${wd[d.weekday - 1]}, ${d.day} ${mo[d.month - 1]}';
}

/// "হিসাব": month total, bazar and rent at a glance, where the money went, and every entry by day.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final _api = ExpenseApi(appState.api);
  late int _year, _month;
  List<Expense> _items = [];
  final _itemsN = ValueNotifier<List<Expense>>([]);
  ExpenseCategory? _filter;
  bool _loading = true;
  String? _error;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _year = now.year;
    _month = now.month;
    _load();
  }

  Future<void> _load() async {
    final id = ++_req;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (from, to) = monthRange(_year, _month);
      final items = await _api.list(from, to);
      if (!mounted || id != _req) return;
      setState(() {
        _items = items;
        _itemsN.value = items;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || id != _req) return;
      setState(() {
        _loading = false;
        _error = tr(
          'Could not load your expenses. Check your connection and try again.',
          'হিসাব আনা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
        );
      });
    }
  }

  void _shift(int by) {
    final d = DateTime(_year, _month + by);
    setState(() {
      _year = d.year;
      _month = d.month;
      _items = [];
      _itemsN.value = [];
      _filter = null;
    });
    _load();
  }

  Future<void> _openForm([Expense? e]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false, // drawn by DraftGuard
      useSafeArea: true,
      builder: (_) => _ExpenseForm(api: _api, editing: e),
    );
    if (saved == true && mounted) {
      showToast(
        e == null
            ? tr('Added to expenses', 'হিসাবে যোগ হয়েছে')
            : tr('Expense updated', 'হিসাব বদলানো হয়েছে'),
      );
      _load();
    }
  }

  Future<void> _delete(Expense e) async {
    final ok = await showConfirmDialog(
      context,
      title: tr('Delete this expense?', 'এই খরচটি মুছবেন?'),
      message: '${e.category.label} · ${formatTaka(e.amount)}',
      confirmLabel: tr('Delete', 'মুছুন'),
      cancelLabel: tr('Cancel', 'বাতিল'),
      tone: AppDialogTone.danger,
      icon: Icons.delete_outline_rounded,
      onConfirm: () async {
        try {
          await _api.delete(e.id);
          return null;
        } catch (_) {
          return tr(
            'Could not delete. Try again.',
            'মোছা যায়নি। আবার চেষ্টা করুন।',
          );
        }
      },
    );
    if (ok == true && mounted) {
      showToast(tr('Expense deleted', 'খরচ মুছে গেছে'));
      _load();
    }
  }

  @override
  void dispose() {
    _itemsN.dispose();
    super.dispose();
  }

  void _openCategory(ExpenseCategory c) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _CategoryPage(
        category: c,
        items: _itemsN,
        monthText: monthLabel(_year, _month),
        entry: (e) => _entryCard(e, withDate: true),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sum = summarize(_items);
    final shown = _filter == null
        ? _items
        : [
            for (final e in _items)
              if (e.category == _filter) e,
          ];
    final days = groupByDay(shown);
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Expenses', 'হিসাব'))),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('add-expense'),
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('Add expense', 'খরচ যোগ করুন')),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            _monthNav(),
            const SizedBox(height: 12),
            _hero(sum),
            if (_error != null)
              _ErrorBox(message: _error!, onRetry: _load)
            else if (_loading && _items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_items.isEmpty)
              EmptyState(
                icon: Icons.account_balance_wallet_outlined,
                title: tr('No expenses this month', 'এই মাসে কোনো খরচ নেই'),
                message: tr(
                  'Add your bazar, rent and other costs and the total shows up here.',
                  'বাজার, বাসা ভাড়া ও অন্য খরচ যোগ করুন, মোট হিসাব এখানে দেখা যাবে।',
                ),
              )
            else ...[
              const SizedBox(height: 16),
              _breakdown(sum),
              const SizedBox(height: 12),
              _filterChips(sum),
              if (_filter != null) _filterSummary(sum),
              for (final d in days) _dayBlock(d, now),
            ],
          ],
        ),
      ),
    );
  }

  Widget _monthNav() {
    return Row(
      children: [
        IconButton(
          key: const ValueKey('prev-month'),
          tooltip: tr('Previous month', 'আগের মাস'),
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: () => _shift(-1),
        ),
        Expanded(
          child: Text(
            monthLabel(_year, _month),
            key: const ValueKey('month-label'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          key: const ValueKey('next-month'),
          tooltip: tr('Next month', 'পরের মাস'),
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: () => _shift(1),
        ),
      ],
    );
  }

  Widget _hero(ExpenseSummary sum) {
    Widget tile(ExpenseCategory c) => Expanded(
      child: GestureDetector(
        key: ValueKey('open-tile-${c.name}'),
        onTap: () => _openCategory(c),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(c.icon, size: 20, color: c.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        formatTaka(sum.of(c).amount),
                        key: ValueKey('tile-${c.name}'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Total this month', 'এই মাসের মোট খরচ'),
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatTaka(sum.total),
              key: const ValueKey('month-total'),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 36,
              ),
            ),
          ),
          Text(
            tr('${sum.count} entries', '${n(sum.count)}টি এন্ট্রি'),
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              tile(ExpenseCategory.bazar),
              const SizedBox(width: 10),
              tile(ExpenseCategory.rent),
            ],
          ),
        ],
      ),
    );
  }

  Widget _breakdown(ExpenseSummary sum) {
    final cats = [
      for (final c in ExpenseCategory.values)
        if (sum.of(c).amount > 0) c,
    ]..sort((a, b) => sum.of(b).amount.compareTo(sum.of(a).amount));
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Where it went', 'টাকা কোথায় গেল'),
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            for (final c in cats)
              InkWell(
                key: ValueKey('open-cat-${c.name}'),
                onTap: () => _openCategory(c),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Icon(c.icon, size: 16, color: c.color),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatTaka(sum.of(c).amount),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: sum.total == 0
                              ? 0
                              : sum.of(c).amount / sum.total,
                          minHeight: 6,
                          color: c.color,
                          backgroundColor: scheme.outlineVariant.withValues(
                            alpha: 0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _filterChips(ExpenseSummary sum) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              key: const ValueKey('filter-all'),
              label: Text(tr('All', 'সব')),
              selected: _filter == null,
              onSelected: (_) => setState(() => _filter = null),
            ),
          ),
          for (final c in ExpenseCategory.values)
            if (sum.of(c).count > 0)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  key: ValueKey('filter-${c.name}'),
                  avatar: Icon(c.icon, size: 16, color: c.color),
                  label: Text(c.label),
                  selected: _filter == c,
                  onSelected: (_) =>
                      setState(() => _filter = _filter == c ? null : c),
                ),
              ),
        ],
      ),
    );
  }

  Widget _filterSummary(ExpenseSummary sum) {
    final c = _filter!;
    final r = sum.of(c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr(
                '${c.label} · ${r.count} entries',
                '${c.label} · ${n(r.count)}টি এন্ট্রি',
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            formatTaka(r.amount),
            key: const ValueKey('filter-total'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
        ],
      ),
    );
  }

  /// One expense row. In a category page (`withDate`) the date is shown instead of the category.
  Widget _entryCard(Expense e, {bool withDate = false}) {
    final date = isBn
        ? banglaDateWithYear(e.spentOn)
        : '${e.spentOn.day} ${monthLabel(e.spentOn.year, e.spentOn.month)}';
    final subtitle = withDate
        ? (e.note == null ? date : '$date · ${e.category.label}')
        : (e.note == null ? null : e.category.label);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        key: ValueKey('expense-${e.id}'),
        onTap: () => _openForm(e),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: e.category.color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(e.category.icon, color: e.category.color, size: 22),
        ),
        title: Text(
          e.note ?? e.category.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: subtitle == null
            ? null
            : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatTaka(e.amount),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            IconButton(
              key: ValueKey('delete-${e.id}'),
              tooltip: tr('Delete', 'মুছুন'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              onPressed: () => _delete(e),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayBlock(ExpenseDay d, DateTime now) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _dayLabel(d.date, now),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                formatTaka(d.total),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        for (final e in d.items) _entryCard(e),
      ],
    );
  }
}

/// Every entry of one category this month, newest first, each with its date.
class _CategoryPage extends StatelessWidget {
  const _CategoryPage({
    required this.category,
    required this.items,
    required this.monthText,
    required this.entry,
  });
  final ExpenseCategory category;
  final ValueNotifier<List<Expense>> items;
  final String monthText;
  final Widget Function(Expense) entry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(category.label)),
      body: ValueListenableBuilder<List<Expense>>(
        valueListenable: items,
        builder: (context, all, _) {
          final list = [
            for (final e in all)
              if (e.category == category) e,
          ];
          final total = list.fold<int>(0, (a, e) => a + e.amount);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(category.icon, color: category.color),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(
                              '$monthText · ${list.length} entries',
                              '$monthText · ${n(list.length)}টি এন্ট্রি',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              formatTaka(total),
                              key: const ValueKey('category-total'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 30,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (list.isEmpty)
                EmptyState(
                  icon: category.icon,
                  title: tr('Nothing here', 'কিছু নেই'),
                  message: tr(
                    'No ${category.label} entries this month.',
                    'এই মাসে ${bnPossessive(category.label)} কোনো এন্ট্রি নেই।',
                  ),
                )
              else
                for (final e in list) entry(e),
            ],
          );
        },
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        OutlinedButton(
          key: const ValueKey('retry-expenses'),
          onPressed: onRetry,
          child: Text(tr('Try again', 'আবার চেষ্টা করুন')),
        ),
      ],
    ),
  );
}

/// Add or edit one expense. Pops `true` once it is saved on the server.
class _ExpenseForm extends StatefulWidget {
  const _ExpenseForm({required this.api, this.editing});
  final ExpenseApi api;
  final Expense? editing;

  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  late final _amount = TextEditingController(
    text: widget.editing == null ? '' : n(widget.editing!.amount),
  );
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  late ExpenseCategory _cat = widget.editing?.category ?? ExpenseCategory.bazar;
  late DateTime _day = widget.editing == null
      ? DateTime.now()
      : widget.editing!.spentOn;
  bool _busy = false;
  String? _amountErr, _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    dropFocus();
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (d != null && mounted) setState(() => _day = d);
  }

  Future<void> _save() async {
    final amount = parseAmount(_amount.text);
    if (amount == null) {
      dropFocus();
      setState(
        () => _amountErr = tr(
          'Enter an amount in whole taka (1 – 1,00,00,000)',
          'পূর্ণ টাকায় পরিমাণ লিখুন (১ – ১,০০,০০,০০০)',
        ),
      );
      return;
    }
    setState(() {
      _amountErr = null;
      _error = null;
      _busy = true;
    });
    try {
      final e = widget.editing;
      if (e == null) {
        await widget.api.add(
          amount: amount,
          category: _cat,
          note: _note.text,
          spentOn: instantForDay(_day, DateTime.now()),
        );
      } else {
        final same =
            _day.year == e.spentOn.year &&
            _day.month == e.spentOn.month &&
            _day.day == e.spentOn.day;
        await widget.api.update(
          e.id,
          amount: amount,
          category: _cat,
          note: _note.text,
          spentOn: same ? null : instantForDay(_day, DateTime.now()),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = tr(
          'Could not save. Check your connection and try again.',
          'সেভ করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing != null;
    return DraftGuard(
      fields: [_amount, _note],
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          // keyboard, or the system navigation bar under the sheet
          MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom +
              20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                editing
                    ? tr('Edit expense', 'খরচ বদলান')
                    : tr('Add expense', 'খরচ যোগ করুন'),
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('expense-amount'),
                controller: _amount,
                autofocus: !editing,
                keyboardType: TextInputType.number,
                inputFormatters: [amountDigitsOnly],
                decoration: InputDecoration(
                  labelText: tr('Amount (৳)', 'পরিমাণ (৳)'),
                  errorText: _amountErr,
                ),
                onChanged: (_) {
                  if (_amountErr != null) setState(() => _amountErr = null);
                },
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in ExpenseCategory.values)
                    ChoiceChip(
                      key: ValueKey('cat-${c.name}'),
                      avatar: Icon(c.icon, size: 16, color: c.color),
                      label: Text(c.label),
                      selected: _cat == c,
                      onSelected: (_) => setState(() => _cat = c),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                key: const ValueKey('expense-date'),
                onPressed: _pickDay,
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text(
                  _dayLabel(
                    DateTime(_day.year, _day.month, _day.day),
                    DateTime.now(),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('expense-note'),
                controller: _note,
                maxLength: 200,
                decoration: InputDecoration(
                  labelText: tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                  hintText: tr(
                    'e.g. rice, fish, vegetables',
                    'যেমন: চাল, মাছ, সবজি',
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: AppColors.danger(Theme.of(context).brightness),
                    ),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('expense-save'),
                  onPressed: _busy ? null : _save,
                  child: Text(
                    _busy
                        ? tr('Saving…', 'সেভ হচ্ছে…')
                        : tr('Save', 'সেভ করুন'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

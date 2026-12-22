import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../services/app_links.dart';
import '../services/ledger_api.dart';
import '../theme.dart';
import '../utils/bangla_format.dart';
import '../utils/expenses.dart';
import '../utils/ledger.dart';
import '../widgets/app_dialog.dart';
import '../widgets/common.dart';
import '../widgets/draft_guard.dart';

void openLedger(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const LedgerScreen()));

/// How long "Undo" is offered after deleting a person.
const personUndoWindow = Duration(seconds: 6);

/// People deleted on screen whose server delete waits for the undo window (key → name + timer).
/// Kept outside the screen so Undo still works (and the Today card stays right) after leaving it.
final _pendingPersonDeletes = <String, ({String name, Timer timer})>{};

/// Entries without the people whose delete is waiting for its undo window.
List<LedgerEntry> _withoutPendingDeletes(List<LedgerEntry> items) =>
    _pendingPersonDeletes.isEmpty
    ? items
    : [
        for (final e in items)
          if (!_pendingPersonDeletes.containsKey(personKey(e.person))) e,
      ];

/// Quietly re-reads the totals for the Today card; without a connection nothing changes.
Future<void> _refreshLedgerTotals() async {
  try {
    final items = await LedgerApi(appState.api).list();
    ledgerTotalsNotifier.value = ledgerTotals(
      groupPeople(_withoutPendingDeletes(items)),
    );
  } catch (_) {}
}

String _date(DateTime d) =>
    isBn ? banglaDateWithYear(d) : '${d.day} ${monthLabel(d.year, d.month)}';

/// "ধার-দেনা": what I will get, what I owe, and every person with their balance.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key});

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  final _api = LedgerApi(appState.api);
  final _itemsN = ValueNotifier<List<LedgerEntry>>([]);
  final _search = TextEditingController();
  bool _loading = true;
  bool _loaded = false;
  String? _error;
  String _query = '';
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // a waiting person delete keeps its timer: Undo still works from the Today screen
    _itemsN.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = ++_req;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = _withoutPendingDeletes(await _api.list());
      if (!mounted || id != _req) return;
      setState(() {
        _itemsN.value = items;
        _loading = false;
        _loaded = true;
      });
      ledgerTotalsNotifier.value = ledgerTotals(groupPeople(items));
    } catch (_) {
      if (!mounted || id != _req) return;
      setState(() {
        _loading = false;
        _error = tr(
          'Could not load your ledger. Check your connection and try again.',
          'ধার-দেনার হিসাব আনা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
        );
      });
    }
  }

  List<String> get _names => [
    for (final p in groupPeople(_itemsN.value)) p.name,
  ];

  /// Opens the entry sheet; [prefill] sets person/kind/amount for a new entry.
  Future<bool> _openForm(
    BuildContext ctx, {
    LedgerEntry? editing,
    String? person,
    LedgerKind? kind,
    int? amount,
  }) async {
    // a new entry could land on a person whose delete is still waiting: finish those first
    await _flushPersonDeletes();
    if (!ctx.mounted) return false;
    final saved = await showModalBottomSheet<bool>(
      context: ctx,
      isScrollControlled: true,
      showDragHandle: false, // drawn by DraftGuard
      useSafeArea: true,
      builder: (_) => _EntryForm(
        api: _api,
        editing: editing,
        names: _names,
        entries: _itemsN.value,
        person: person,
        kind: kind,
        amount: amount,
      ),
    );
    if (saved == true && mounted) {
      showToast(
        editing == null
            ? tr('Added to your ledger', 'ধার-দেনায় যোগ হয়েছে')
            : tr('Entry updated', 'লেনদেন বদলানো হয়েছে'),
      );
      await _load();
      return true;
    }
    return false;
  }

  Future<void> _deleteEntry(BuildContext ctx, LedgerEntry e) async {
    final ok = await showConfirmDialog(
      ctx,
      title: tr('Delete this entry?', 'এই লেনদেনটি মুছবেন?'),
      message: '${e.person} · ${e.kind.label} · ${formatTaka(e.amount)}',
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
      showToast(tr('Entry deleted', 'লেনদেন মুছে গেছে'));
      await _load();
    }
  }

  /// Returns the new name when the rename went through.
  Future<String?> _rename(BuildContext ctx, LedgerPerson p) async {
    final others = [
      for (final o in groupPeople(_itemsN.value))
        if (o.key != p.key) o,
    ];
    final res = await showModalBottomSheet<({String to, bool merged})>(
      context: ctx,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _RenameSheet(api: _api, from: p.name, others: others),
    );
    if (res != null && mounted) {
      showToast(
        res.merged
            ? tr(
                'Merged into ${res.to}',
                '${bnPossessive(res.to)} সাথে এক করা হয়েছে',
              )
            : tr('Name changed', 'নাম বদলানো হয়েছে'),
      );
      await _load();
      return res.to;
    }
    return null;
  }

  /// Hides the person at once and deletes them on the server only after
  /// [personUndoWindow], so "Undo" is a plain local restore (nothing to re-create).
  Future<bool> _deletePerson(BuildContext ctx, LedgerPerson p) async {
    final ok = await showConfirmDialog(
      ctx,
      title: tr('Delete ${p.name}?', '${bnObject(p.name)} মুছবেন?'),
      message: tr(
        'All ${p.entries.length} entries with ${p.name} will be deleted.',
        '${bnPossessive(p.name)} সব ${n(p.entries.length)}টি লেনদেন মুছে যাবে।',
      ),
      confirmLabel: tr('Delete', 'মুছুন'),
      cancelLabel: tr('Cancel', 'বাতিল'),
      tone: AppDialogTone.danger,
      icon: Icons.delete_outline_rounded,
    );
    if (ok != true || !mounted) return false;
    HapticFeedback.mediumImpact();
    final key = p.key;
    final before = _itemsN.value;
    _pendingPersonDeletes[key]?.timer.cancel();
    _pendingPersonDeletes[key] = (
      name: p.name,
      timer: Timer(personUndoWindow, () => _commitPersonDelete(key)),
    );
    _setItems(_withoutPendingDeletes(before));
    showUndo(
      tr('${p.name} deleted', '${bnObject(p.name)} মুছে ফেলা হয়েছে'),
      () => _undoPersonDelete(key),
      duration: personUndoWindow,
    );
    return true;
  }

  void _setItems(List<LedgerEntry> items) {
    if (!mounted) return;
    setState(() => _itemsN.value = items);
    ledgerTotalsNotifier.value = ledgerTotals(groupPeople(items));
  }

  void _undoPersonDelete(String key) {
    final pending = _pendingPersonDeletes.remove(key);
    if (pending == null) return;
    pending.timer.cancel();
    if (!mounted) return;
    HapticFeedback.selectionClick();
    _load();
  }

  Future<void> _commitPersonDelete(String key) async {
    final pending = _pendingPersonDeletes[key];
    if (pending == null) return;
    try {
      await _api.deletePerson(pending.name);
    } catch (_) {
      if (mounted) {
        showToast(
          tr(
            'Could not delete ${pending.name}. Try again.',
            '${bnObject(pending.name)} মোছা যায়নি। আবার চেষ্টা করুন।',
          ),
          error: true,
        );
      }
    } finally {
      _pendingPersonDeletes.remove(key);
      if (mounted) {
        await _load();
      } else {
        await _refreshLedgerTotals();
      }
    }
  }

  /// Ends every waiting undo window now (used before a new entry could reuse the name).
  Future<void> _flushPersonDeletes() async {
    if (_pendingPersonDeletes.isEmpty) return;
    messengerKey.currentState?.hideCurrentSnackBar();
    for (final key in [..._pendingPersonDeletes.keys]) {
      _pendingPersonDeletes[key]?.timer.cancel();
      await _commitPersonDelete(key);
    }
  }

  void _openPerson(String key) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _PersonPage(
        personKey: key,
        items: _itemsN,
        onAdd: (ctx, name, {kind, amount}) =>
            _openForm(ctx, person: name, kind: kind, amount: amount),
        onEdit: (ctx, e) => _openForm(ctx, editing: e),
        onDelete: _deleteEntry,
        onRename: _rename,
        onDeletePerson: _deletePerson,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Lending / Loans', 'ধার-দেনা'))),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('add-ledger'),
        onPressed: () => _openForm(context),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('New entry', 'নতুন লেনদেন')),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ValueListenableBuilder<List<LedgerEntry>>(
          valueListenable: _itemsN,
          builder: (context, items, _) {
            final people = groupPeople(items);
            final totals = ledgerTotals(people);
            final q = personKey(_query);
            bool match(LedgerPerson p) => q.isEmpty || p.key.contains(q);
            final open = [
              for (final p in people)
                if (!p.settled && match(p)) p,
            ];
            final settled = [
              for (final p in people)
                if (p.settled && match(p)) p,
            ];
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                _hero(totals),
                if (_error != null)
                  _ErrorBox(message: _error!, onRetry: _load)
                else if (_loading && !_loaded)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (items.isEmpty)
                  EmptyState(
                    icon: Icons.handshake_outlined,
                    title: tr('No loans yet', 'এখনো কোনো ধার-দেনা নেই'),
                    message: tr(
                      'Note who you lent money to or borrowed from, and what was paid back. Tap "New entry".',
                      'কাকে ধার দিলেন বা কার কাছ থেকে নিলেন, আর কী ফেরত এল, লিখে রাখুন। "নতুন লেনদেন" চাপুন।',
                    ),
                  )
                else ...[
                  if (people.length > 8)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TextField(
                        key: const ValueKey('ledger-search'),
                        controller: _search,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: tr('Search by name', 'নাম দিয়ে খুঁজুন'),
                        ),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                  const SizedBox(height: 8),
                  for (final p in open) _personRow(p),
                  if (open.isEmpty && settled.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(tr('No one found', 'কাউকে পাওয়া যায়নি')),
                      ),
                    ),
                  if (settled.isNotEmpty)
                    Theme(
                      data: Theme.of(context)
                          .copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        key: const ValueKey('settled-section'),
                        tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                        title: Text(
                          tr(
                            'Settled (${settled.length})',
                            'মিটে গেছে (${n(settled.length)})',
                          ),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                        children: [for (final p in settled) _personRow(p)],
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _hero(LedgerTotals t) {
    Widget tile(String key, String label, int amount, IconData icon) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 16, color: Colors.white70),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatTaka(amount),
                    key: ValueKey(key),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 22,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          tile(
            'ledger-get-total',
            tr('I will get', 'আমি পাবো'),
            t.toGet,
            Icons.south_west_rounded,
          ),
          const SizedBox(width: 10),
          tile(
            'ledger-owe-total',
            tr('I owe', 'আমি দেব'),
            t.toOwe,
            Icons.north_east_rounded,
          ),
        ],
      ),
    );
  }

  Widget _personRow(LedgerPerson p) {
    final b = p.balance;
    return Opacity(
      opacity: p.settled ? 0.6 : 1,
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          key: ValueKey('person-${p.key}'),
          onTap: () => _openPerson(p.key),
          leading: _Avatar(name: p.name),
          title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            tr(
              '${p.entries.length} entries',
              '${n(p.entries.length)}টি লেনদেন',
            ),
          ),
          trailing: _BalanceChip(
            key: ValueKey('balance-chip-${p.key}'),
            balance: b,
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.done(Theme.of(context).brightness)
            .withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        initial.toUpperCase(),
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: AppColors.done(Theme.of(context).brightness),
        ),
      ),
    );
  }
}

/// Says who pays whom, from my side: "আপনাকে দেবে ৳৩,০০০" (they owe me) /
/// "আপনি দেবেন ৳৩০০" (I owe them) / "মিটে গেছে". Wraps to two lines on narrow screens.
class _BalanceChip extends StatelessWidget {
  const _BalanceChip({required this.balance, super.key});
  final int balance;

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final color = balance > 0
        ? AppColors.done(b)
        : balance < 0
        ? AppColors.warn(b)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final text = balance == 0
        ? tr('Settled', 'মিটে গেছে')
        : balance > 0
        ? tr(
            'Owes you ${formatTaka(balance)}',
            'আপনাকে দেবে ${formatTaka(balance)}',
          )
        : tr(
            'You owe ${formatTaka(-balance)}',
            'আপনি দেবেন ${formatTaka(-balance)}',
          );
    return Container(
      constraints: const BoxConstraints(maxWidth: 140),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        maxLines: 2,
        softWrap: true,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 13,
          height: 1.2,
        ),
      ),
    );
  }
}

typedef _AddCb = Future<bool> Function(
  BuildContext ctx,
  String name, {
  LedgerKind? kind,
  int? amount,
});

/// One person: the balance in a sentence, settle-up, reminder, rename/delete and every entry with its date.
class _PersonPage extends StatefulWidget {
  const _PersonPage({
    required this.personKey,
    required this.items,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.onRename,
    required this.onDeletePerson,
  });
  final String personKey;
  final ValueNotifier<List<LedgerEntry>> items;
  final _AddCb onAdd;
  final Future<bool> Function(BuildContext, LedgerEntry) onEdit;
  final Future<void> Function(BuildContext, LedgerEntry) onDelete;
  final Future<String?> Function(BuildContext, LedgerPerson) onRename;
  final Future<bool> Function(BuildContext, LedgerPerson) onDeletePerson;

  @override
  State<_PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<_PersonPage> {
  /// Follows a rename, so the page stays on the same person.
  late String _key = widget.personKey;

  _AddCb get onAdd => widget.onAdd;
  Future<bool> Function(BuildContext, LedgerEntry) get onEdit => widget.onEdit;
  Future<void> Function(BuildContext, LedgerEntry) get onDelete =>
      widget.onDelete;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<LedgerEntry>>(
      valueListenable: widget.items,
      builder: (context, all, _) {
        final matches = [
          for (final p in groupPeople(all))
            if (p.key == _key) p,
        ];
        if (matches.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('Lending / Loans', 'ধার-দেনা'))),
            body: EmptyState(
              icon: Icons.handshake_outlined,
              title: tr('No entries', 'কোনো লেনদেন নেই'),
              message: tr(
                'Nothing left with this person.',
                'এই ব্যক্তির সাথে আর কিছু নেই।',
              ),
            ),
          );
        }
        final p = matches.first;
        final b = p.balance;
        final settle = settleUp(b);
        return Scaffold(
          appBar: AppBar(
            title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                key: const ValueKey('rename-person'),
                tooltip: tr('Rename', 'নাম বদলান'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final to = await widget.onRename(context, p);
                  if (to != null && mounted) {
                    // stay here: follow the new name (or the merged person)
                    setState(() => _key = personKey(to));
                  }
                },
              ),
              IconButton(
                key: const ValueKey('delete-person'),
                tooltip: tr('Delete person', 'ব্যক্তিকে মুছুন'),
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  if (await widget.onDeletePerson(context, p) &&
                      context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            key: const ValueKey('add-person-entry'),
            onPressed: () => onAdd(context, p.name),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('New entry', 'নতুন লেনদেন')),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      balanceSentence(p.name, b),
                      key: const ValueKey('balance-sentence'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    if (settle != null) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            key: const ValueKey('settle-up'),
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: AppColors.navy,
                            ),
                            onPressed: () => onAdd(
                              context,
                              p.name,
                              kind: settle.kind,
                              amount: settle.amount,
                            ),
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text(
                              b > 0
                                  ? tr('Got it back', 'ফেরত পেলাম')
                                  : tr('Settle up', 'মিটিয়ে দিলাম'),
                            ),
                          ),
                          if (b > 0)
                            OutlinedButton.icon(
                              key: const ValueKey('send-reminder'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white70),
                              ),
                              onPressed: () async {
                                final ok = await shareText(
                                  reminderMessage(p.name, b),
                                );
                                if (!ok) {
                                  showToast(
                                    tr(
                                      'Could not open sharing',
                                      'শেয়ার খোলা যায়নি',
                                    ),
                                    error: true,
                                  );
                                }
                              },
                              icon: const Icon(Icons.send_rounded, size: 18),
                              label: Text(
                                tr('Send reminder', 'মনে করিয়ে দিন'),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              for (final e in p.entries) _entryCard(context, e),
            ],
          ),
        );
      },
    );
  }

  Widget _entryCard(BuildContext context, LedgerEntry e) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        key: ValueKey('ledger-${e.id}'),
        onTap: () => onEdit(context, e),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: e.kind.color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(e.kind.icon, color: e.kind.color, size: 22),
        ),
        title: Text(
          e.note ?? e.kind.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          e.note == null ? _date(e.on) : '${_date(e.on)} · ${e.kind.label}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatTaka(e.amount),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            IconButton(
              key: ValueKey('delete-ledger-${e.id}'),
              tooltip: tr('Delete', 'মুছুন'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              onPressed: () => onDelete(context, e),
            ),
          ],
        ),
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
          key: const ValueKey('retry-ledger'),
          onPressed: onRetry,
          child: Text(tr('Try again', 'আবার চেষ্টা করুন')),
        ),
      ],
    ),
  );
}

/// Rename a person on every entry. Pops the new name once the server accepted it.
class _RenameSheet extends StatefulWidget {
  const _RenameSheet({
    required this.api,
    required this.from,
    this.others = const [],
  });
  final LedgerApi api;
  final String from;

  /// Everyone else, to warn before two people are merged by a rename.
  final List<LedgerPerson> others;

  @override
  State<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<_RenameSheet> {
  late final _name = TextEditingController(text: widget.from);
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final to = _name.text.trim();
    if (to.isEmpty) {
      setState(() => _err = tr('Enter a name', 'নাম লিখুন'));
      return;
    }
    final other = widget.others
        .where((o) => o.key == personKey(to))
        .firstOrNull;
    if (other != null) {
      final b = other.balance;
      final merge = await showConfirmDialog(
        context,
        title: tr('Merge two people?', 'দুজনকে এক করবেন?'),
        message: tr(
          'There is already someone with this name (${other.name}, ${formatTaka(b.abs())}). Merge the two?',
          'এই নামে আরেকজন আছে (${other.name}, ${formatTaka(b.abs())})। দুজনকে এক করবেন?',
        ),
        confirmLabel: tr('Merge', 'এক করুন'),
        cancelLabel: tr('Cancel', 'বাতিল'),
        icon: Icons.merge_rounded,
      );
      if (merge != true || !mounted) return;
    }
    setState(() {
      _err = null;
      _busy = true;
    });
    try {
      await widget.api.renamePerson(widget.from, to);
      // one spelling for the merged person
      if (other != null && other.name != to) {
        await widget.api.renamePerson(to, to);
      }
      if (mounted) {
        Navigator.of(context).pop((to: to, merged: other != null));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err = tr(
          'Could not save. Check your connection and try again.',
          'সেভ করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      // keyboard, or the system navigation bar under the sheet
      MediaQuery.viewInsetsOf(context).bottom +
          MediaQuery.paddingOf(context).bottom +
          20,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Rename', 'নাম বদলান'),
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('rename-field'),
          controller: _name,
          autofocus: true,
          maxLength: 60,
          decoration: InputDecoration(
            labelText: tr('Name', 'নাম'),
            errorText: _err,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('rename-save'),
            onPressed: _busy ? null : _save,
            child: Text(
              _busy ? tr('Saving…', 'সেভ হচ্ছে…') : tr('Save', 'সেভ করুন'),
            ),
          ),
        ),
      ],
    ),
  );
}

/// New or edited entry. Pops `true` once it is saved on the server.
class _EntryForm extends StatefulWidget {
  const _EntryForm({
    required this.api,
    required this.names,
    this.entries = const [],
    this.editing,
    this.person,
    this.kind,
    this.amount,
  });
  final LedgerApi api;
  final List<String> names;

  /// Everything already saved, to warn when a repayment is more than what is owed.
  final List<LedgerEntry> entries;
  final LedgerEntry? editing;
  final String? person;
  final LedgerKind? kind;
  final int? amount;

  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  late final _person = TextEditingController(
    text: widget.editing?.person ?? widget.person ?? '',
  );
  late final _amount = TextEditingController(
    text: widget.editing != null
        ? n(widget.editing!.amount)
        : widget.amount != null
        ? n(widget.amount!)
        : '',
  );
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  late LedgerKind _kind =
      widget.editing?.kind ?? widget.kind ?? LedgerKind.lent;
  late DateTime _day = widget.editing?.on ?? DateTime.now();
  bool _busy = false;
  String? _personErr, _amountErr, _error;

  /// The over-repayment warning was shown and Save was tapped once: the next Save goes through.
  bool _overAck = false;

  /// What is still owed in the direction of a repayment ("ফেরত পেলাম": they owe me;
  /// "ফেরত দিলাম": I owe them), without the entry being edited. Null for lent/borrowed.
  int? get _remaining {
    if (_kind != LedgerKind.received && _kind != LedgerKind.paid) return null;
    final key = personKey(_person.text);
    if (key.isEmpty) return null;
    var balance = 0;
    for (final e in widget.entries) {
      if (e.id != widget.editing?.id && personKey(e.person) == key) {
        balance += e.signed;
      }
    }
    final left = _kind == LedgerKind.received ? balance : -balance;
    return left > 0 ? left : 0;
  }

  /// The remaining amount when the typed repayment is more than that, else null.
  int? get _overBy {
    final left = _remaining;
    final amount = parseAmount(_amount.text);
    if (left == null || amount == null || amount <= left) return null;
    return left;
  }

  @override
  void dispose() {
    _person.dispose();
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
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (d != null && mounted) setState(() => _day = d);
  }

  List<String> get _suggestions {
    final q = personKey(_person.text);
    return [
      for (final s in widget.names)
        if (personKey(s) != q && (q.isEmpty || personKey(s).contains(q))) s,
    ].take(6).toList();
  }

  Future<void> _save() async {
    final name = _person.text.trim();
    final amount = parseAmount(_amount.text);
    final nameErr = name.isEmpty ? tr('Enter a name', 'নাম লিখুন') : null;
    final amountErr = amount == null
        ? tr(
            'Enter an amount in whole taka (1 – 1,00,00,000)',
            'পূর্ণ টাকায় পরিমাণ লিখুন (১ – ১,০০,০০,০০০)',
          )
        : null;
    if (nameErr != null || amountErr != null) {
      dropFocus();
      setState(() {
        _personErr = nameErr;
        _amountErr = amountErr;
      });
      return;
    }
    if (_overBy != null && !_overAck) {
      // the warning is on screen; a second tap saves anyway
      HapticFeedback.lightImpact();
      setState(() => _overAck = true);
      return;
    }
    setState(() {
      _personErr = null;
      _amountErr = null;
      _error = null;
      _busy = true;
    });
    try {
      final e = widget.editing;
      if (e == null) {
        await widget.api.add(
          person: name,
          kind: _kind,
          amount: amount!,
          note: _note.text,
          on: instantForDay(_day, DateTime.now()),
        );
      } else {
        final same =
            _day.year == e.on.year &&
            _day.month == e.on.month &&
            _day.day == e.on.day;
        await widget.api.update(
          e.id,
          person: name,
          kind: _kind,
          amount: amount!,
          note: _note.text,
          on: same ? null : instantForDay(_day, DateTime.now()),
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
    final sugg = _suggestions;
    final over = _overBy;
    return DraftGuard(
      fields: [_person, _amount, _note],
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
                    ? tr('Edit entry', 'লেনদেন বদলান')
                    : tr('New entry', 'নতুন লেনদেন'),
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final k in LedgerKind.values)
                    ChoiceChip(
                      key: ValueKey('kind-${k.name}'),
                      avatar: Icon(k.icon, size: 16, color: k.color),
                      label: Text(k.label),
                      selected: _kind == k,
                      onSelected: (_) => setState(() {
                        _kind = k;
                        _overAck = false;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('ledger-person'),
                controller: _person,
                maxLength: 60,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: tr('Person', 'কার সাথে'),
                  errorText: _personErr,
                ),
                onChanged: (_) => setState(() {
                  _personErr = null;
                  _overAck = false;
                }),
              ),
              if (sugg.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final s in sugg)
                        ActionChip(
                          key: ValueKey('suggest-${personKey(s)}'),
                          label: Text(s, overflow: TextOverflow.ellipsis),
                          onPressed: () => setState(() {
                            _person.text = s;
                            _personErr = null;
                            _overAck = false;
                          }),
                        ),
                    ],
                  ),
                ),
              TextField(
                key: const ValueKey('ledger-amount'),
                controller: _amount,
                keyboardType: TextInputType.number,
                inputFormatters: [amountDigitsOnly],
                decoration: InputDecoration(
                  labelText: tr('Amount (৳)', 'পরিমাণ (৳)'),
                  errorText: _amountErr,
                ),
                onChanged: (_) => setState(() {
                  _amountErr = null;
                  _overAck = false;
                }),
              ),
              if (over != null) _overWarning(context, over),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                key: const ValueKey('ledger-date'),
                onPressed: _pickDay,
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text(
                  _date(DateTime(_day.year, _day.month, _day.day)),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('ledger-note'),
                controller: _note,
                maxLength: 200,
                decoration: InputDecoration(
                  labelText: tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                  hintText: tr(
                    'e.g. for the shop rent',
                    'যেমন: দোকান ভাড়ার জন্য',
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
                  key: const ValueKey('ledger-save'),
                  onPressed: _busy ? null : _save,
                  child: Text(
                    _busy
                        ? tr('Saving…', 'সেভ হচ্ছে…')
                        : over != null && _overAck
                        ? tr('Save anyway', 'তবুও সেভ করুন')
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

  /// "বাকি মাত্র ৳৮০০ — বেশি দিলে উল্টো দেনা হবে" with a chip that fills in what is left.
  Widget _overWarning(BuildContext context, int left) {
    final color = AppColors.warn(Theme.of(context).brightness);
    final received = _kind == LedgerKind.received;
    final text = left == 0
        ? received
              ? tr(
                  'Nothing is owed to you here — saving this means you will owe them',
                  'এখানে আপনার কোনো পাওনা নেই — সেভ করলে উল্টো আপনার দেনা হবে',
                )
              : tr(
                  'You owe nothing here — saving this means they will owe you',
                  'এখানে আপনার কোনো দেনা নেই — সেভ করলে উল্টো পাওনা হবে',
                )
        : received
        ? tr(
            'Only ${formatTaka(left)} is left — more than that flips it into a debt',
            'বাকি মাত্র ${formatTaka(left)} — বেশি দিলে উল্টো দেনা হবে',
          )
        : tr(
            'Only ${formatTaka(left)} is left — more than that means they will owe you',
            'বাকি মাত্র ${formatTaka(left)} — বেশি দিলে উল্টো পাওনা হবে',
          );
    return Padding(
      key: const ValueKey('ledger-over-warning'),
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          if (left > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ActionChip(
                key: const ValueKey('ledger-fill-remaining'),
                avatar: Icon(Icons.check_rounded, size: 16, color: color),
                label: Text(
                  tr('Use ${formatTaka(left)}', '${formatTaka(left)} নিন'),
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _amount.text = n(left);
                    _amountErr = null;
                    _overAck = false;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Compact Today card: what I will get and what I owe. Opens the ledger.
class LedgerCard extends StatefulWidget {
  const LedgerCard({super.key});

  @override
  State<LedgerCard> createState() => _LedgerCardState();
}

class _LedgerCardState extends State<LedgerCard> {
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  /// Quietly reads the totals; without a connection the card just shows no numbers.
  Future<void> _refresh() => _refreshLedgerTotals();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: const ValueKey('ledger-card'),
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const LedgerScreen()),
            );
            if (mounted) _refresh();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.done(b).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.handshake_rounded,
                    size: 20,
                    color: AppColors.done(b),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Lending / Loans', 'ধার-দেনা'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      ValueListenableBuilder<LedgerTotals?>(
                        valueListenable: ledgerTotalsNotifier,
                        builder: (context, t, _) => Text(
                          t == null
                              ? tr(
                                  'Who owes you, who you owe',
                                  'কে আপনাকে দেবে, কাকে আপনি দেবেন',
                                )
                              : tr(
                                  'Get ${formatTaka(t.toGet)} · Owe ${formatTaka(t.toOwe)}',
                                  'পাবো ${formatTaka(t.toGet)} · দেব ${formatTaka(t.toOwe)}',
                                ),
                          key: const ValueKey('ledger-card-totals'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

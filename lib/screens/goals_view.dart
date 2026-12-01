import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import '../theme.dart';
import '../widgets/app_dialog.dart';
import '../widgets/common.dart';

class GoalsView extends StatelessWidget {
  const GoalsView({super.key});

  Future<void> _addGoal(BuildContext context) async {
    final ok = await showAppDialog<bool>(context, builder: (_) => const _NewGoalDialog());
    if (ok == true) showToast('Goal added');
  }

  Future<void> _confirmDelete(BuildContext context, Goal g) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete goal?',
      message: '"${g.title}" will be removed. Its tasks stay in your list.',
      confirmLabel: 'Delete',
      icon: Icons.delete_outline_rounded,
      tone: AppDialogTone.danger,
      onConfirm: () => appState.deleteGoal(g),
    );
    if (ok == true) showToast('Goal deleted');
  }

  @override
  Widget build(BuildContext context) {
    final goals = appState.goals;
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        goals.isEmpty
            ? ListView(primary: false, children: const [
                EmptyState(
                  icon: Icons.flag_rounded,
                  title: 'No goals yet',
                  message: 'Set a goal, attach tasks to it, and watch your progress grow.',
                ),
              ])
            : ListView.builder(
                primary: false,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                itemCount: goals.length,
                itemBuilder: (context, i) {
                  final g = goals[i];
                  final color = g.progress >= 100 ? AppColors.green : Theme.of(context).colorScheme.primary;
                  return FadeSlideIn(
                    key: ValueKey(g.id),
                    index: i,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        children: [
                          ProgressRing(value: g.progress / 100, label: '${g.progress}%', size: 64, color: color),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(g.title,
                                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                                if (g.targetDate != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text('Target: ${DateFormat.yMMMd().format(g.targetDate!)}',
                                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                                  ),
                                const SizedBox(height: 10),
                                TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0, end: g.progress / 100),
                                  duration: const Duration(milliseconds: 800),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, v, _) => LinearProgressIndicator(
                                    value: v,
                                    minHeight: 8,
                                    color: color,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text.rich(
                                  TextSpan(children: [
                                    TextSpan(text: '${g.completed} done · ${g.pending} pending · '),
                                    TextSpan(
                                      text: '${g.missed} missed',
                                      style: TextStyle(
                                        color: g.missed > 0 ? AppColors.rose : null,
                                        fontWeight: g.missed > 0 ? FontWeight.w700 : null,
                                      ),
                                    ),
                                  ]),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded),
                            tooltip: 'Delete goal',
                            onPressed: () => _confirmDelete(context, g),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            heroTag: 'goal',
            onPressed: () => _addGoal(context),
            icon: const Icon(Icons.add_rounded),
            label: const Text('New goal'),
          ),
        ),
      ],
    );
  }
}

/// The "New goal" form: a name plus an optional target date (quick chips or a date picker).
class _GoalForm {
  final name = TextEditingController();
  DateTime? target;
  bool picked = false; // target came from the date picker rather than a quick chip
  void dispose() => name.dispose();
}

class _NewGoalDialog extends StatelessWidget {
  const _NewGoalDialog();

  @override
  Widget build(BuildContext context) {
    return AppFormDialog<_GoalForm>(
      icon: Icons.flag_rounded,
      title: 'New goal',
      message: 'Group tasks under a goal and watch your progress grow.',
      confirmLabel: 'Add goal',
      create: _GoalForm.new,
      dispose: (f) => f.dispose(),
      validate: (f) => f.name.text.trim().isEmpty ? 'Give your goal a name' : null,
      builder: (context, f, scope) {
        DateTime inMonths(int m) {
          final n = DateTime.now();
          return DateTime(n.year, n.month + m, n.day);
        }

        bool sameDay(DateTime? a, DateTime b) => a != null && a.year == b.year && a.month == b.month && a.day == b.day;
        void pick(DateTime? d, {bool custom = false}) {
          f.target = d;
          f.picked = custom;
          scope.rebuild();
        }

        Widget chip(String label, bool selected, VoidCallback onTap, {IconData? icon}) => ChoiceChip(
              label: Text(label),
              avatar: icon == null ? null : Icon(icon, size: 16),
              selected: selected,
              showCheckmark: false,
              onSelected: scope.busy ? null : (_) => onTap(),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            );

        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: f.name,
            autofocus: true,
            enabled: !scope.busy,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onChanged: (_) => scope.rebuild(),
            onSubmitted: (_) => scope.submit(),
            decoration: fieldDecoration(context, 'Goal', icon: Icons.flag_outlined, hint: 'e.g. Finish my course'),
          ),
          const SizedBox(height: 16),
          Text('Target date', style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            chip('None', f.target == null, () => pick(null)),
            chip('In 1 month', !f.picked && sameDay(f.target, inMonths(1)), () => pick(inMonths(1))),
            chip('In 3 months', !f.picked && sameDay(f.target, inMonths(3)), () => pick(inMonths(3))),
            chip(
              f.picked && f.target != null ? DateFormat.yMMMd().format(f.target!) : 'Pick date…',
              f.picked && f.target != null,
              () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: f.target ?? inMonths(1),
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
                );
                if (d != null && context.mounted) pick(d, custom: true);
              },
              icon: Icons.event_rounded,
            ),
          ]),
        ]);
      },
      onSubmit: (f) => appState.addGoal(f.name.text.trim(), f.target),
    );
  }
}

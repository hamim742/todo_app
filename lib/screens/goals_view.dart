import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

class GoalsView extends StatelessWidget {
  const GoalsView({super.key});

  Future<void> _addGoal(BuildContext context) async {
    final ctrl = TextEditingController();
    DateTime? target;
    String? error;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('New goal'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => error == null ? null : setState(() => error = null),
                decoration: fieldDecoration(ctx, 'Goal', error: error, icon: Icons.flag_outlined, hint: 'e.g. Finish my course'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                icon: const Icon(Icons.event_rounded),
                label: Text(target == null ? 'Target date (optional)' : DateFormat.yMMMd().format(target!)),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: DateTime.now().add(const Duration(days: 30)),
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
                  );
                  if (d != null) setState(() => target = d);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (ctrl.text.trim().isEmpty) {
                  setState(() => error = 'Give your goal a name');
                  return;
                }
                Navigator.pop(ctx);
                final err = await appState.addGoal(ctrl.text.trim(), target);
                if (err != null) showToast(err, error: true);
              },
              child: const Text('Add goal'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _confirmDelete(BuildContext context, Goal g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Delete goal?'),
        content: Text('"${g.title}" will be removed. Its tasks stay in your list.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.rose),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final err = await appState.deleteGoal(g);
      if (err != null) showToast(err, error: true);
    }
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

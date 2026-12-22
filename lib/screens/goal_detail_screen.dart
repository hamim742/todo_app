import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/dates.dart' show fullDate;
import '../utils/goals_logic.dart';
import '../widgets/common.dart';
import 'goals_view.dart';
import 'task_form.dart';
import 'task_tile.dart';
import '../utils/task_status.dart';

void openGoalDetail(BuildContext context, String goalId) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => GoalDetailScreen(goalId: goalId)),
    );

/// One goal in full: overall progress, and every task of it — still to do, missed, and done.
class GoalDetailScreen extends StatelessWidget {
  const GoalDetailScreen({super.key, required this.goalId});
  final String goalId;

  Goal? _goal() {
    for (final g in appState.goals) {
      if (g.id == goalId) return g;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final g = _goal();
        if (g == null) {
          // deleted (here or on another device): nothing left to show
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Text(tr('Goal not found', 'লক্ষ্যটি পাওয়া যায়নি')),
            ),
          );
        }
        return _body(context, g);
      },
    );
  }

  Widget _body(BuildContext context, Goal g) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final text = Theme.of(context).textTheme;

    final mine = appState.tasks.where((t) => t.goalId == g.id).toList();
    final todo = mine.where((t) => !t.completed && !t.isMissedNow).toList()
      ..sort((a, c) => a.dueAt.compareTo(c.dueAt));
    final missed = mine.where((t) => t.isMissedNow).toList()
      ..sort((a, c) => a.dueAt.compareTo(c.dueAt));
    final done = mine.where((t) => t.completed).toList()
      ..sort(
        (a, c) =>
            (c.completedAt ?? c.dueAt).compareTo(a.completedAt ?? a.dueAt),
      );

    final achieved = isAchieved(g);
    final deadline = goalDeadline(g.targetDate, DateTime.now());
    final pct = mine.isEmpty ? 0 : (done.length * 100 / mine.length).round();

    Widget section(String title, Color color, IconData icon, List<Task> list) {
      if (list.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: title,
            color: color,
            icon: icon,
            count: list.length,
          ),
          for (var i = 0; i < list.length; i++)
            TaskCard(
              key: ValueKey('gd-${list[i].id}'),
              task: list[i],
              busy: appState.busyIds.contains(list[i].id),
              index: i + 1,
              completedStyle: identical(list, done),
            ),
        ],
      );
    }

    Widget stat(String value, String label, Color color) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: text.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Goal', 'লক্ষ্য')),
        actions: [
          PopupMenuButton<String>(
            key: const ValueKey('goal-detail-menu'),
            tooltip: tr('Goal options', 'লক্ষ্যের অপশন'),
            onSelected: (v) async {
              if (v == 'edit') {
                await GoalsView.openGoalDialog(context, goal: g);
              } else if (await GoalsView.confirmDelete(context, g) &&
                  context.mounted) {
                Navigator.of(context).pop();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'edit',
                child: Text(tr('Edit goal', 'লক্ষ্য এডিট করুন')),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  tr('Delete goal', 'লক্ষ্য মুছুন'),
                  style: const TextStyle(color: AppColors.rose),
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('goal-detail-add'),
        heroTag: 'goal-detail',
        onPressed: () => showTaskForm(context, initialGoalId: g.id),
        icon: const Icon(Icons.add_task_rounded),
        label: Text(tr('Add task', 'কাজ যোগ করুন')),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: achieved
                  ? AppColors.aqua.withValues(alpha: 0.22)
                  : scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GoalRing(
                      value: pct / 100,
                      label: '${n(pct)}%',
                      size: 92,
                      achieved: achieved,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.title,
                            key: const ValueKey('goal-detail-title'),
                            style: text.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (achieved)
                            Text(
                              tr('Goal achieved 🎉', 'লক্ষ্য পূরণ হয়েছে 🎉'),
                              style: text.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.blue,
                              ),
                            )
                          else if (deadline != null)
                            Text(
                              '${fullDate(g.targetDate!)} · ${deadline.label}',
                              style: text.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            )
                          else
                            Text(
                              tr('No target date', 'কোনো শেষ তারিখ নেই'),
                              style: text.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: pct / 100,
                    minHeight: 8,
                    backgroundColor: scheme.outlineVariant.withValues(
                      alpha: 0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  mine.isEmpty
                      ? tr('No tasks yet', 'এখনো কোনো কাজ নেই')
                      : tr(
                          '${done.length} of ${mine.length} tasks done',
                          '${n(mine.length)}টির মধ্যে ${n(done.length)}টি কাজ শেষ',
                        ),
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    stat(n(mine.length), tr('Total', 'মোট'), AppColors.blue),
                    const SizedBox(width: 8),
                    stat(
                      n(done.length),
                      tr('Done', 'শেষ'),
                      AppColors.tomorrow(b),
                    ),
                    const SizedBox(width: 8),
                    stat(
                      n(todo.length),
                      tr('To do', 'বাকি'),
                      AppColors.today(b),
                    ),
                    if (missed.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      stat(
                        n(missed.length),
                        tr('Missed', 'মিস'),
                        AppColors.rose,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (mine.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
              child: Column(
                children: [
                  Icon(
                    Icons.checklist_rounded,
                    size: 48,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    tr(
                      'Add the first task for this goal',
                      'এই লক্ষ্যের প্রথম কাজটি যোগ করুন',
                    ),
                    textAlign: TextAlign.center,
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      'Tasks you add here count toward the goal’s progress.',
                      'এখানে যোগ করা কাজগুলো লক্ষ্যের অগ্রগতিতে গোনা হবে।',
                    ),
                    textAlign: TextAlign.center,
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            section(
              tr('To do', 'বাকি আছে'),
              AppColors.today(b),
              Icons.radio_button_unchecked_rounded,
              todo,
            ),
            section(
              tr('Missed', 'মিস হয়েছে'),
              AppColors.rose,
              Icons.alarm_off_rounded,
              missed,
            ),
            section(
              tr('Done', 'শেষ হয়েছে'),
              AppColors.tomorrow(b),
              Icons.check_circle_rounded,
              done,
            ),
          ],
        ],
      ),
    );
  }
}

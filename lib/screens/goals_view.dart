import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/goals_logic.dart';
import '../widgets/app_dialog.dart';
import '../widgets/common.dart';
import 'task_form.dart';
import '../l10n/lang.dart';
import '../utils/dates.dart' show fullDate;

/// Example goals offered on the empty screen — tapping one opens the New-goal dialog with it filled in.
List<String> get goalExamples => isBn
    ? [
        'কোর্স শেষ করা',
        '১২টি বই পড়া',
        'আমার অ্যাপ চালু করা',
        'সপ্তাহে ৩ দিন ব্যায়াম',
      ]
    : [
        'Finish my course',
        'Read 12 books',
        'Launch my app',
        'Exercise 3×/week',
      ];

class GoalsView extends StatelessWidget {
  const GoalsView({super.key});

  Future<void> _openGoalDialog(
    BuildContext context, {
    Goal? goal,
    String? initialTitle,
  }) async {
    final ok = await showAppDialog<bool>(
      context,
      builder: (_) => _GoalDialog(goal: goal, initialTitle: initialTitle),
    );
    if (ok == true) {
      showToast(
        goal == null
            ? tr('Goal added', 'লক্ষ্য যোগ হয়েছে')
            : tr('Goal updated', 'লক্ষ্য আপডেট হয়েছে'),
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, Goal g) async {
    final ok = await showConfirmDialog(
      context,
      title: tr('Delete goal?', 'লক্ষ্য মুছবেন?'),
      message: tr(
        '"${g.title}" will be removed. Its tasks stay in your list.',
        '"${g.title}" মুছে যাবে। এর কাজগুলো আপনার তালিকায় থেকে যাবে।',
      ),
      confirmLabel: tr('Delete', 'মুছুন'),
      icon: Icons.delete_outline_rounded,
      tone: AppDialogTone.danger,
      onConfirm: () => appState.deleteGoal(g),
    );
    if (ok == true) showToast(tr('Goal deleted', 'লক্ষ্য মুছে ফেলা হয়েছে'));
  }

  @override
  Widget build(BuildContext context) {
    // The home screen builds this as a `const` widget, so it must listen to the app state itself
    // (otherwise adding / editing / deleting a goal would not show until something else rebuilt it).
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) => _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final goals = appState.goals;
    final b = Theme.of(context).brightness;
    final now = DateTime.now();
    final sections = splitGoals(goals);
    final totals = goalTotals(goals);
    var idx = 1;

    Widget card(Goal g, {required bool achieved}) => _GoalCard(
      key: ValueKey('goal-${g.id}'),
      goal: g,
      index: idx++,
      achieved: achieved,
      now: now,
      onEdit: () => _openGoalDialog(context, goal: g),
      onDelete: () => _confirmDelete(context, g),
      onAddTask: () => showTaskForm(context, initialGoalId: g.id),
    );

    return Stack(
      children: [
        ListView(
          primary: false,
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            FadeSlideIn(
              child: _GoalsHero(
                totals: totals,
                average: averageProgress(sections.inProgress),
              ),
            ),
            if (goals.isEmpty)
              _GoalsEmpty(
                onExample: (t) => _openGoalDialog(context, initialTitle: t),
              )
            else ...[
              if (sections.inProgress.isNotEmpty) ...[
                SectionHeader(
                  title: tr('In progress', 'চলছে'),
                  color: AppColors.today(b),
                  icon: Icons.trending_up_rounded,
                  count: sections.inProgress.length,
                ),
                for (final g in sections.inProgress) card(g, achieved: false),
              ],
              if (sections.achieved.isNotEmpty) ...[
                SectionHeader(
                  title: tr('Achieved', 'অর্জিত'),
                  color: AppColors.tomorrow(b),
                  icon: Icons.emoji_events_rounded,
                  count: sections.achieved.length,
                ),
                for (final g in sections.achieved) card(g, achieved: true),
              ],
            ],
          ],
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            heroTag: 'goal',
            onPressed: () => _openGoalDialog(context),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('New goal', 'নতুন লক্ষ্য')),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------------------------------ hero
class _GoalsHero extends StatelessWidget {
  const _GoalsHero({required this.totals, required this.average});
  final GoalTotals totals;
  final int average;

  @override
  Widget build(BuildContext context) {
    final empty = totals.goals == 0;
    Widget pill(String text, {Color? fill}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fill ?? Colors.white.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.3),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          if (empty)
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.flag_rounded,
                color: Colors.white,
                size: 36,
              ),
            )
          else
            ProgressRing(
              key: const ValueKey('hero-ring'),
              value: average / 100,
              label: '${n(average)}%',
            ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  goalsHeadline(totals),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  empty
                      ? tr(
                          'Break big dreams into tasks and watch your progress grow.',
                          'বড় স্বপ্নকে ছোট ছোট কাজে ভাগ করুন, আর দেখুন কতটা এগোলেন।',
                        )
                      : tr(
                          'Average progress of goals in progress',
                          'চলমান লক্ষ্যগুলোর গড় অগ্রগতি',
                        ),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 13,
                  ),
                ),
                if (!empty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      pill(
                        tr(
                          '${totals.done} task${totals.done == 1 ? '' : 's'} done',
                          '${n(totals.done)}টি কাজ সম্পন্ন',
                        ),
                      ),
                      pill(
                        tr(
                          '${totals.pending} pending',
                          '${n(totals.pending)}টি বাকি',
                        ),
                      ),
                      if (totals.missed > 0)
                        pill(
                          tr(
                            '${totals.missed} missed',
                            '${n(totals.missed)}টি মিস',
                          ),
                          fill: AppColors.rose.withValues(alpha: 0.9),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------ card
class _GoalCard extends StatelessWidget {
  const _GoalCard({
    super.key,
    required this.goal,
    required this.index,
    required this.achieved,
    required this.now,
    required this.onEdit,
    required this.onDelete,
    required this.onAddTask,
  });
  final Goal goal;
  final int index;
  final bool achieved;
  final DateTime now;
  final VoidCallback onEdit, onDelete, onAddTask;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final dark = b == Brightness.dark;
    final text = Theme.of(context).textTheme;
    final deadline = goalDeadline(goal.targetDate, now);
    final (softBg, softFg) = AppColors.softPill(b);

    final Color deadlineColor = switch (deadline?.tone) {
      DeadlineTone.overdue => AppColors.rose,
      DeadlineTone.today => dark ? AppColors.amber : const Color(0xFFB45309),
      _ => AppColors.tomorrowFill(b),
    };

    Widget chip(String label, Color fg, Color bg, {IconData? icon}) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: fg),
                const SizedBox(width: 4),
              ],
              // wraps onto a second line instead of overflowing on narrow phones / long labels
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        );

    final blueTint = dark
        ? AppColors.sky.withValues(alpha: 0.16)
        : AppColors.blue.withValues(alpha: 0.10);
    final blueText = dark ? AppColors.sky : AppColors.blue;
    final missedOn = goal.missed > 0;

    return FadeSlideIn(
      index: index,
      child: Opacity(
        opacity: achieved ? 0.9 : 1,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.7),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.28 : 0.05),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 4, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GoalRing(
                      value: goal.progress / 100,
                      label: '${n(goal.progress)}%',
                      achieved: achieved,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              goal.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (achieved)
                              chip(
                                tr('Achieved', 'অর্জিত'),
                                softFg,
                                softBg,
                                icon: Icons.emoji_events_rounded,
                              )
                            else if (deadline != null)
                              chip(
                                '${fullDate(goal.targetDate!)} · ${deadline.label}',
                                deadlineColor,
                                deadlineColor.withValues(alpha: 0.14),
                                icon: Icons.event_rounded,
                              )
                            else
                              Text(
                                tr('No target date', 'কোনো শেষ তারিখ নেই'),
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: tr('Goal options', 'লক্ষ্যের অপশন'),
                      icon: const Icon(Icons.more_vert_rounded),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'edit',
                          child: _MenuRow(
                            Icons.edit_outlined,
                            tr('Edit goal', 'লক্ষ্য সম্পাদনা'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: _MenuRow(
                            Icons.delete_outline_rounded,
                            tr('Delete goal', 'লক্ষ্য মুছুন'),
                            danger: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      chip(
                        tr(
                          '${goal.completed} done',
                          '${n(goal.completed)}টি সম্পন্ন',
                        ),
                        softFg,
                        softBg,
                      ),
                      chip(
                        tr(
                          '${goal.pending} pending',
                          '${n(goal.pending)}টি বাকি',
                        ),
                        blueText,
                        blueTint,
                      ),
                      chip(
                        tr('${goal.missed} missed', '${n(goal.missed)}টি মিস'),
                        missedOn ? AppColors.rose : scheme.onSurfaceVariant,
                        missedOn
                            ? AppColors.rose.withValues(alpha: 0.14)
                            : scheme.onSurfaceVariant.withValues(alpha: 0.1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: onAddTask,
                    icon: const Icon(Icons.add_task_rounded, size: 18),
                    label: Text(tr('Add task', 'কাজ যোগ করুন')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label, {this.danger = false});
  final IconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? Theme.of(context).colorScheme.error : null;
    return Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 12),
        Text(
          label,
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// 64 px progress ring: a BLUE → SKY gradient stroke on a soft track; animates from 0 on first show and on change.
class GoalRing extends StatelessWidget {
  const GoalRing({
    super.key,
    required this.value,
    required this.label,
    this.size = 64,
    this.achieved = false,
  });
  final double value; // 0..1
  final String label;
  final double size;
  final bool achieved;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _GradientRingPainter(
            v,
            scheme.outlineVariant.withValues(alpha: 0.6),
          ),
          child: Center(
            child: achieved
                ? Icon(
                    Icons.emoji_events_rounded,
                    size: 26,
                    color: AppColors.done(Theme.of(context).brightness),
                  )
                : Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _GradientRingPainter extends CustomPainter {
  _GradientRingPainter(this.value, this.track);
  final double value;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.12;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (value > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..shader = const SweepGradient(
            colors: [AppColors.blue, AppColors.sky],
            transform: GradientRotation(-math.pi / 2),
          ).createShader(Offset.zero & size),
      );
    }
  }

  @override
  bool shouldRepaint(_GradientRingPainter old) =>
      old.value != value || old.track != track;
}

// ------------------------------------------------------------------------------------------ empty state
class _GoalsEmpty extends StatelessWidget {
  const _GoalsEmpty({required this.onExample});
  final void Function(String title) onExample;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    Widget badge(IconData icon, Color fg, Alignment a) => Align(
      alignment: a,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: fg.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: fg),
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.85 + 0.15 * t, child: child),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        child: Column(
          children: [
            SizedBox(
              width: 200,
              height: 140,
              child: Stack(
                children: [
                  Center(
                    child: Container(
                      width: 108,
                      height: 108,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppColors.heroGradient,
                      ),
                      child: const Icon(
                        Icons.flag_rounded,
                        size: 52,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  badge(
                    Icons.trending_up_rounded,
                    AppColors.done(b),
                    const Alignment(-0.95, -0.5),
                  ),
                  badge(
                    Icons.emoji_events_rounded,
                    AppColors.tomorrowFill(b),
                    const Alignment(0.95, -0.65),
                  ),
                  badge(
                    Icons.add_task_rounded,
                    AppColors.sky,
                    const Alignment(0.85, 0.8),
                  ),
                  badge(
                    Icons.checklist_rounded,
                    AppColors.blue,
                    const Alignment(-0.8, 0.8),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text(
              tr(
                'Set a goal you care about',
                'আপনার পছন্দের একটি লক্ষ্য ঠিক করুন',
              ),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'A goal groups related tasks and shows how far along you are. Try one of these:',
                'লক্ষ্য সম্পর্কিত কাজগুলোকে একসাথে রাখে আর দেখায় আপনি কতটা এগিয়েছেন। এগুলোর একটা দিয়ে শুরু করুন:',
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in goalExamples)
                  ActionChip(
                    label: Text(e),
                    avatar: const Icon(Icons.add_rounded, size: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    onPressed: () => onExample(e),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------ new / edit dialog
/// The goal form: a name plus an optional target date (quick chips or a date picker).
class _GoalForm {
  final name = TextEditingController();
  DateTime? target;
  bool picked = false; // target came from the date picker (or an existing date) rather than a quick chip
  void dispose() => name.dispose();
}

class _GoalDialog extends StatelessWidget {
  const _GoalDialog({this.goal, this.initialTitle});
  final Goal? goal; // set → edit mode
  final String? initialTitle;

  @override
  Widget build(BuildContext context) {
    final editing = goal != null;
    return AppFormDialog<_GoalForm>(
      icon: Icons.flag_rounded,
      title: editing
          ? tr('Edit goal', 'লক্ষ্য সম্পাদনা')
          : tr('New goal', 'নতুন লক্ষ্য'),
      message: editing
          ? tr(
              'Rename it or change the target date.',
              'নাম বা শেষ তারিখ বদলান।',
            )
          : tr(
              'Group tasks under a goal and watch your progress grow.',
              'কাজগুলো একটি লক্ষ্যের অধীনে রাখুন আর অগ্রগতি দেখুন।',
            ),
      confirmLabel: editing
          ? tr('Save changes', 'পরিবর্তন সংরক্ষণ')
          : tr('Add goal', 'লক্ষ্য যোগ করুন'),
      create: () => _GoalForm()
        ..name.text = goal?.title ?? initialTitle ?? ''
        ..target = goal?.targetDate
        ..picked = goal?.targetDate != null,
      dispose: (f) => f.dispose(),
      validate: (f) => f.name.text.trim().isEmpty
          ? tr('Give your goal a name', 'লক্ষ্যের একটা নাম দিন')
          : null,
      builder: (context, f, scope) {
        DateTime inMonths(int m) {
          final n = DateTime.now();
          return DateTime(n.year, n.month + m, n.day);
        }

        bool sameDay(DateTime? a, DateTime b) =>
            a != null &&
            a.year == b.year &&
            a.month == b.month &&
            a.day == b.day;
        void pick(DateTime? d, {bool custom = false}) {
          f.target = d;
          f.picked = custom;
          scope.rebuild();
        }

        Widget chip(
          String label,
          bool selected,
          VoidCallback onTap, {
          IconData? icon,
        }) => ChoiceChip(
          label: Text(label),
          avatar: icon == null ? null : Icon(icon, size: 16),
          selected: selected,
          showCheckmark: false,
          onSelected: scope.busy ? null : (_) => onTap(),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: f.name,
              autofocus: true,
              enabled: !scope.busy,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onChanged: (_) => scope.rebuild(),
              onSubmitted: (_) => scope.submit(),
              decoration: fieldDecoration(
                context,
                tr('Goal', 'লক্ষ্য'),
                icon: Icons.flag_outlined,
                hint: tr('e.g. Finish my course', 'যেমন: কোর্স শেষ করা'),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Target date', 'শেষ তারিখ'),
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                chip(
                  tr('No date', 'তারিখ নেই'),
                  f.target == null,
                  () => pick(null),
                ),
                chip(
                  tr('In 1 month', '১ মাসে'),
                  !f.picked && sameDay(f.target, inMonths(1)),
                  () => pick(inMonths(1)),
                ),
                chip(
                  tr('In 3 months', '৩ মাসে'),
                  !f.picked && sameDay(f.target, inMonths(3)),
                  () => pick(inMonths(3)),
                ),
                chip(
                  f.picked && f.target != null
                      ? fullDate(f.target!)
                      : tr('Pick…', 'বাছুন…'),
                  f.picked && f.target != null,
                  () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: f.target ?? inMonths(1),
                      firstDate: DateTime.now().subtract(
                        const Duration(days: 365),
                      ),
                      lastDate: DateTime.now().add(
                        const Duration(days: 365 * 10),
                      ),
                    );
                    if (d != null && context.mounted) pick(d, custom: true);
                  },
                  icon: Icons.event_rounded,
                ),
              ],
            ),
          ],
        );
      },
      onSubmit: (f) => editing
          ? appState.updateGoal(
              goal!,
              title: f.name.text.trim(),
              target: f.target,
            )
          : appState.addGoal(f.name.text.trim(), f.target),
    );
  }
}

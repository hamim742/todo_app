import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../theme.dart';
import '../utils/completed_stats.dart';
import '../widgets/common.dart';
import 'task_tile.dart';
import 'weekly_report_screen.dart';
import '../l10n/lang.dart';

/// "Achievements" page: hero with totals / streak / on-time rate, a 7-day chart, filters and a list
/// grouped by the day each task was finished.
class CompletedView extends StatefulWidget {
  const CompletedView({super.key});

  @override
  State<CompletedView> createState() => _CompletedViewState();
}

class _CompletedViewState extends State<CompletedView> {
  CompletedFilter _filter = CompletedFilter.all;

  @override
  Widget build(BuildContext context) {
    // Listens by itself: a const parent would otherwise never rebuild this page.
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final now = DateTime.now();
        final all = appState.completed;

        if (all.isEmpty) {
          return _scroll([const _AchievementEmpty()]);
        }

        final stats = computeStats(all, now);
        final counts = filterCounts(all, now);
        final shown = applyFilter(all, _filter, now);
        final groups = groupByCompletionDay(shown, now);
        var idx = 2;

        return _scroll([
          FadeSlideIn(child: _Hero(stats: stats)),
          // the shareable weekly report card
          FadeSlideIn(
            index: 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: OutlinedButton.icon(
                key: const ValueKey('open-weekly-report'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () => openWeeklyReport(context),
                icon: const Icon(Icons.ios_share_rounded),
                label: Text(
                  tr(
                    'Weekly report — share your week',
                    'সাপ্তাহিক রিপোর্ট — আপনার সপ্তাহ শেয়ার করুন',
                  ),
                ),
              ),
            ),
          ),
          FadeSlideIn(
            index: 1,
            child: _FilterRow(
              selected: _filter,
              counts: counts,
              onSelect: (f) => setState(() => _filter = f),
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.02),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            child: Column(
              key: ValueKey(_filter),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (groups.isEmpty)
                  EmptyState(
                    icon: Icons.filter_alt_off_rounded,
                    title: tr(
                      'Nothing here for this filter',
                      'এই ফিল্টারে কিছু নেই',
                    ),
                    message: tr(
                      'No completed tasks match "${_filter.label}".',
                      '"${_filter.label}" ফিল্টারে শেষ করা কোনো কাজ নেই।',
                    ),
                    action: FilledButton.tonalIcon(
                      onPressed: () =>
                          setState(() => _filter = CompletedFilter.all),
                      icon: const Icon(Icons.done_all_rounded),
                      label: Text(tr('Show all', 'সব দেখুন')),
                    ),
                  ),
                for (final g in groups) ...[
                  SectionHeader(
                    title: g.label,
                    color: AppColors.done(Theme.of(context).brightness),
                    icon: Icons.event_available_rounded,
                    count: g.count,
                  ),
                  for (final t in g.tasks)
                    TaskCard(
                      key: ValueKey('c-${t.id}'),
                      task: t,
                      busy: appState.busyIds.contains(t.id),
                      index: idx++,
                      completedStyle: true,
                    ),
                ],
                if (groups.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.done_all_rounded,
                          size: 15,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            tr(
                              'Tap the check to move a task back to pending.',
                              'টিক চিহ্নে চাপ দিলে কাজটা আবার বাকি তালিকায় যাবে।',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ]);
      },
    );
  }

  Widget _scroll(List<Widget> children) => RefreshIndicator(
    onRefresh: appState.refresh,
    child: ListView(
      primary: false,
      physics: const AlwaysScrollableScrollPhysics(),
      // room so the floating "New task" button never covers the last card
      padding: const EdgeInsets.only(top: 4, bottom: 120),
      children: children,
    ),
  );
}

// ---------------------------------------------------------------- hero
class _Hero extends StatelessWidget {
  const _Hero({required this.stats});
  final CompletedStats stats;

  @override
  Widget build(BuildContext context) {
    final rate = stats.onTimeRate;
    final white70 = Colors.white.withValues(alpha: 0.85);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue.withValues(alpha: 0.35),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: stats.doneTotal.toDouble()),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: n(v.round()),
                              style: const TextStyle(
                                fontSize: 40,
                                fontWeight: FontWeight.w900,
                                height: 1.05,
                              ),
                            ),
                            TextSpan(
                              text: tr(
                                stats.doneTotal == 1
                                    ? '  task completed'
                                    : '  tasks completed',
                                'টি কাজ শেষ',
                              ),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        '${stats.doneToday} today · ${stats.doneThisWeek} this week',
                        'আজ ${n(stats.doneToday)} · এই সপ্তাহে ${n(stats.doneThisWeek)}',
                      ),
                      style: TextStyle(color: white70, fontSize: 13.5),
                    ),
                    if (stats.streak >= 1) ...[
                      const SizedBox(height: 12),
                      _StreakPill(days: stats.streak),
                    ],
                  ],
                ),
              ),
              if (rate != null) ...[
                const SizedBox(width: 12),
                Column(
                  children: [
                    ProgressRing(
                      value: rate / 100,
                      label: '${n(rate)}%',
                      size: 78,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr('on time', 'সময়মতো'),
                      style: TextStyle(
                        color: white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          _WeekChart(days: stats.last7),
        ],
      ),
    );
  }
}

class _StreakPill extends StatelessWidget {
  const _StreakPill({required this.days});
  final int days;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.local_fire_department_rounded,
          size: 18,
          color: Color(0xFFFFD166),
        ),
        const SizedBox(width: 4),
        Text(
          tr('$days-day streak', 'টানা ${n(days)} দিন'),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

/// Seven rounded bars that grow from zero on first paint; today's bar is solid white.
class _WeekChart extends StatelessWidget {
  const _WeekChart({required this.days});
  final List<DayCount> days;

  static const _maxBar = 62.0;

  @override
  Widget build(BuildContext context) {
    final maxCount = days.fold<int>(0, (m, d) => math.max(m, d.count));
    return SizedBox(
      height: _maxBar + 44,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < days.length; i++)
            Expanded(
              child: TweenAnimationBuilder<double>(
                key: ValueKey('bar-$i'),
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 500 + i * 70),
                curve: Curves.easeOutCubic,
                builder: (context, t, _) {
                  final d = days[i];
                  final isToday = i == days.length - 1;
                  final h = d.count == 0
                      ? 4.0
                      : 8 + (_maxBar - 8) * d.count / maxCount;
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(
                        height: 18,
                        child: d.count > 0
                            ? Opacity(
                                opacity: t,
                                child: Text(
                                  n(d.count),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              )
                            : null,
                      ),
                      Container(
                        width: 22,
                        height: h * t,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(
                            alpha: isToday ? 1 : (d.count == 0 ? 0.22 : 0.5),
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        d.label,
                        style: TextStyle(
                          color: Colors.white.withValues(
                            alpha: isToday ? 1 : 0.75,
                          ),
                          fontSize: 11.5,
                          fontWeight: isToday
                              ? FontWeight.w900
                              : FontWeight.w600,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- filters
class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.selected,
    required this.counts,
    required this.onSelect,
  });
  final CompletedFilter selected;
  final Map<CompletedFilter, int> counts;
  final ValueChanged<CompletedFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(
        children: [
          for (final f in CompletedFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: ValueKey('filter-${f.name}'),
                label: Text('${f.label} ${n(counts[f] ?? 0)}'),
                labelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                selected: f == selected,
                showCheckmark: false,
                onSelected: (_) => onSelect(f),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- empty state
class _AchievementEmpty extends StatelessWidget {
  const _AchievementEmpty();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget badge(IconData icon, Color color, double size, Alignment a) => Align(
      alignment: a,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: size, color: color),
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
        padding: const EdgeInsets.fromLTRB(32, 40, 32, 24),
        child: Column(
          children: [
            SizedBox(
              width: 190,
              height: 150,
              child: Stack(
                children: [
                  Center(
                    child: Container(
                      width: 118,
                      height: 118,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppColors.heroGradient,
                      ),
                      child: const Icon(
                        Icons.emoji_events_rounded,
                        size: 58,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  badge(
                    Icons.check_rounded,
                    AppColors.sky,
                    20,
                    const Alignment(-0.95, -0.55),
                  ),
                  badge(
                    Icons.star_rounded,
                    AppColors.amber,
                    22,
                    const Alignment(0.95, -0.7),
                  ),
                  badge(
                    Icons.local_fire_department_rounded,
                    AppColors.rose,
                    20,
                    const Alignment(0.85, 0.75),
                  ),
                  badge(
                    Icons.bolt_rounded,
                    AppColors.blue,
                    18,
                    const Alignment(-0.8, 0.8),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              tr('No completed tasks yet', 'এখনো কোনো কাজ শেষ হয়নি'),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'Finish a task and it lands here — with your streak, your weekly chart and how often you hit the deadline.',
                'কাজ শেষ করলে এখানে আসবে — সাথে আপনার টানা দিনের হিসাব, সাপ্তাহিক চার্ট আর কতবার সময়মতো শেষ করেছেন।',
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

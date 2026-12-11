import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../theme.dart';
import '../utils/completed_stats.dart';
import '../widgets/common.dart';
import 'badges_screen.dart';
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _ShareTile(
                key: const ValueKey('open-weekly-report'),
                onTap: () => openWeeklyReport(context),
                label: tr(
                  'Weekly report — share your week',
                  'সাপ্তাহিক রিপোর্ট — আপনার সপ্তাহ শেয়ার করুন',
                ),
              ),
            ),
          ),
          const FadeSlideIn(
            index: 1,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: BadgesStrip(),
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
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            // soft decorative discs so the gradient doesn't look flat
            Positioned(
              right: -46,
              top: -54,
              child: _Disc(size: 170, alpha: 0.09),
            ),
            Positioned(
              left: -60,
              bottom: -70,
              child: _Disc(size: 190, alpha: 0.06),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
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
                              tween: Tween(
                                begin: 0,
                                end: stats.doneTotal.toDouble(),
                              ),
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
                              style: TextStyle(
                                color: white70,
                                fontSize: 13.5,
                                height: 1.35,
                              ),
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
                            Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                              child: ProgressRing(
                                value: rate / 100,
                                label: '${n(rate)}%',
                                size: 78,
                              ),
                            ),
                            const SizedBox(height: 6),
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
            ),
          ],
        ),
      ),
    );
  }
}

class _Disc extends StatelessWidget {
  const _Disc({required this.size, required this.alpha});
  final double size, alpha;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white.withValues(alpha: alpha),
    ),
  );
}

/// Full-width tile that opens the shareable weekly report.
class _ShareTile extends StatelessWidget {
  const _ShareTile({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.blue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.ios_share_rounded,
                  size: 19,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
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
    return Container(
      height: _maxBar + 44 + 22,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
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
                        width: 20,
                        height: h * t,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(
                            alpha: isToday ? 1 : (d.count == 0 ? 0.22 : 0.5),
                          ),
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        d.label,
                        style: TextStyle(
                          color: Colors.white.withValues(
                            alpha: isToday ? 1 : 0.75,
                          ),
                          fontSize: 11.5,
                          height: 1.5,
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
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 2),
      child: Row(
        children: [
          for (final f in CompletedFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: ValueKey('filter-${f.name}'),
                label: Text('${f.label} ${n(counts[f] ?? 0)}'),
                labelStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: f == selected
                      ? Colors.white
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                selected: f == selected,
                selectedColor: AppColors.blue,
                backgroundColor: Theme.of(context).colorScheme.surface,
                showCheckmark: false,
                onSelected: (_) => onSelect(f),
                side: BorderSide(
                  color: f == selected
                      ? Colors.transparent
                      : Theme.of(context).colorScheme.outlineVariant
                            .withValues(alpha: 0.7),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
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

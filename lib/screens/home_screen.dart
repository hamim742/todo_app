import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import '../theme.dart';
import '../services/planning.dart';
import '../utils/dates.dart';
import '../utils/voice_parser.dart';
import '../widgets/common.dart';
import 'completed_view.dart';
import 'goals_view.dart';
import 'settings_view.dart';
import 'task_form.dart';
import 'voice_sheet.dart';
import 'task_tile.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _index = 0;
  bool _fabExtended = true;

  static const _titles = ['Today', 'Upcoming', 'Missed', 'Completed', 'Goals', 'Settings'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appState.tabRequest.addListener(_onTabRequest);
    appState.planPending.addListener(_onPlanPending);
    // a cold start from a "plan tomorrow" notification: handle it once the first frame is up
    WidgetsBinding.instance.addPostFrameCallback((_) => _onPlanPending());
  }

  bool _planFlowOpen = false;

  void _onPlanPending() {
    if (appState.planPending.value && mounted) _planTomorrow();
  }

  /// "Plan tomorrow": speak first, then review a New-task form that already points at tomorrow.
  Future<void> _planTomorrow() async {
    appState.planPending.value = false;
    if (_planFlowOpen || !mounted) return;
    _planFlowOpen = true;
    setState(() => _index = 0);
    try {
      final spoken = await showVoiceSheet(
        context,
        onTypeInstead: () {
          if (mounted) _openPlanForm(null);
        },
      );
      if (!mounted || spoken == null) return;
      await _openPlanForm(spoken);
    } finally {
      _planFlowOpen = false;
    }
  }

  /// The New-task form for tomorrow: the spoken sentence if there was one (its own date wins), else an empty form
  /// with tomorrow 9:00 AM and the keyboard up.
  Future<void> _openPlanForm(ParsedVoice? spoken) {
    final now = DateTime.now();
    final tomorrow9 = DateTime(now.year, now.month, now.day + 1, 9);
    final base = spoken ?? const ParsedVoice(title: '', dueAt: null, remindBefore: null, repeat: null, priority: null, language: 'en');
    final prefill = base.dueAt != null
        ? base
        : ParsedVoice(
            title: base.title,
            dueAt: tomorrow9,
            remindBefore: base.remindBefore,
            repeat: base.repeat,
            priority: base.priority,
            language: base.language,
          );
    return showTaskForm(context, prefill: prefill);
  }

  void _onTabRequest() {
    final i = appState.tabRequest.value;
    if (i >= 0 && i < _titles.length && mounted) setState(() => _index = i);
    if (i >= 0) appState.tabRequest.value = -1; // consume, so the same tab can be requested again
  }

  @override
  void dispose() {
    appState.tabRequest.removeListener(_onTabRequest);
    appState.planPending.removeListener(_onPlanPending);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back in the foreground: pick up changes quietly (also re-derives "missed").
    if (state == AppLifecycleState.resumed) appState.refresh(silent: true);
  }

  // ---------------------------------------------------------------- helpers
  Widget _card(Task t, int i) => TaskCard(key: ValueKey(t.id), task: t, busy: appState.busyIds.contains(t.id), index: i);

  Future<void> _refresh() => appState.refresh();

  /// Speak a task: the voice sheet first, then the New-task form pre-filled so it can be reviewed and saved.
  Future<void> _voiceAdd() async {
    final spoken = await showVoiceSheet(
      context,
      // the microphone can't be used → open the plain form with the keyboard up (it can dictate too)
      onTypeInstead: () {
        if (mounted) showTaskForm(context);
      },
    );
    if (!mounted || spoken == null) return;
    await showTaskForm(context, prefill: spoken);
  }

  Widget _scroll(List<Widget> children) => RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          primary: false, // two tabs briefly coexist during the fade; don't share the primary controller
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 120),
          children: children,
        ),
      );

  Widget _inlineEmpty(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 6),
        child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );

  // ---------------------------------------------------------------- Today
  Widget _todayTab() {
    final now = DateTime.now();
    final today = appState.today;
    final todayOpen = today.where((t) => !t.isMissed).toList();
    final tomorrow = appState.tomorrow;
    final b = Theme.of(context).brightness;
    final overdue = appState.missed;
    final done = today.where((t) => t.completed).length;
    var n = 1;

    return _scroll([
      FadeSlideIn(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${greeting(now)} 👋',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              Text(DateFormat('EEEE, MMMM d').format(now),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
      FadeSlideIn(index: 1, child: _ProgressCard(done: done, total: today.length, overdue: overdue.length)),
      if (overdue.isNotEmpty) ...[
        SectionHeader(
          title: 'Overdue',
          color: AppColors.rose,
          icon: Icons.warning_amber_rounded,
          count: overdue.length,
          onTap: () => setState(() => _index = 2),
        ),
        for (final t in overdue.take(3)) _card(t, n++),
        if (overdue.length > 3)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.rose),
              onPressed: () => setState(() => _index = 2),
              child: Text('See all ${overdue.length} overdue'),
            ),
          ),
      ],
      SectionHeader(title: 'Today', color: AppColors.today(b), icon: Icons.today_rounded, count: todayOpen.length),
      if (todayOpen.isEmpty) _inlineEmpty(today.isEmpty ? 'Nothing planned for today.' : 'All clear — nice work!'),
      for (final t in todayOpen) _card(t, n++),
      SectionHeader(
        title: 'Tomorrow',
        color: AppColors.tomorrow(b),
        icon: Icons.wb_twilight_rounded,
        count: tomorrow.length,
        chip: DateFormat('EEE, MMM d').format(now.add(const Duration(days: 1))),
      ),
      if (tomorrow.isEmpty)
        showPlanCard(now: now, settings: appState.planning, tomorrowCount: tomorrow.length)
            ? PlanTomorrowCard(onSpeak: _planTomorrow, onType: () => _openPlanForm(null))
            : _inlineEmpty('Nothing planned for tomorrow yet.'),
      for (final t in tomorrow) _card(t, n++),
    ]);
  }

  // ---------------------------------------------------------------- Upcoming (grouped by day)
  Widget _upcomingTab() {
    final tasks = appState.upcoming;
    if (tasks.isEmpty) {
      return _scroll(const [
        EmptyState(icon: Icons.event_available_rounded, title: 'Nothing coming up', message: 'Plan something — tap “New task”.'),
      ]);
    }
    final now = DateTime.now();
    final children = <Widget>[];
    var n = 0;
    int? lastDiff;
    for (final t in tasks) {
      final diff = dayDiff(t.dueAt, now);
      if (diff != lastDiff) {
        lastDiff = diff;
        final section = sectionFor(t.dueAt, missed: false, now: now);
        final count = tasks.where((x) => dayDiff(x.dueAt, now) == diff).length;
        children.add(SectionHeader(
          title: relativeDay(t.dueAt, now),
          color: sectionColor(section, Theme.of(context).brightness),
          icon: section == DaySection.tomorrow ? Icons.wb_twilight_rounded : (section == DaySection.today ? Icons.today_rounded : Icons.calendar_month_rounded),
          count: count,
        ));
      }
      children.add(_card(t, n++));
    }
    return _scroll(children);
  }

  Widget _missedTab() {
    final tasks = appState.missed;
    if (tasks.isEmpty) {
      return _scroll(const [
        EmptyState(icon: Icons.celebration_rounded, title: 'Nothing missed', message: 'You are right on track. Great job!'),
      ]);
    }
    return _scroll([
      FadeSlideIn(
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppColors.rose.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, color: AppColors.rose),
            const SizedBox(width: 10),
            Expanded(child: Text('${tasks.length} task${tasks.length == 1 ? '' : 's'} slipped by. Finish them any time and they move to Completed.')),
          ]),
        ),
      ),
      for (var i = 0; i < tasks.length; i++) _card(tasks[i], i + 1),
    ]);
  }

  Widget _completedTab() => const CompletedView();

  Widget _body() {
    if (_index < 4) {
      if (!appState.firstLoadDone) {
        if (appState.error != null) {
          return _scroll([
            EmptyState(
              icon: Icons.cloud_off_rounded,
              title: "Couldn't load your tasks",
              message: appState.error!,
              action: FilledButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
            ),
          ]);
        }
        return const SkeletonList();
      }
    }
    return switch (_index) {
      0 => _todayTab(),
      1 => _upcomingTab(),
      2 => _missedTab(),
      3 => _completedTab(),
      4 => const GoalsView(),
      _ => const SettingsView(),
    };
  }

  // ---------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final missedCount = appState.missed.length;
        return Scaffold(
          appBar: AppBar(
            title: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(_titles[_index], key: ValueKey(_index)),
            ),
            actions: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: appState.loading
                    ? const Padding(
                        key: ValueKey('spin'),
                        padding: EdgeInsets.all(16),
                        child: SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
                      )
                    : const SizedBox(key: ValueKey('idle'), width: 16),
              ),
            ],
          ),
          body: Column(
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child: (appState.error != null && appState.firstLoadDone)
                    ? MaterialBanner(
                        content: Text(appState.error!),
                        leading: const Icon(Icons.wifi_off_rounded),
                        actions: [TextButton(onPressed: _refresh, child: const Text('Retry'))],
                      )
                    : const SizedBox(width: double.infinity),
              ),
              Expanded(
                child: NotificationListener<UserScrollNotification>(
                  onNotification: (n) {
                    if (n.depth != 0) return false;
                    final extend = n.direction != ScrollDirection.reverse;
                    if (extend != _fabExtended) setState(() => _fabExtended = extend);
                    return false;
                  },
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    switchInCurve: Curves.easeOutCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(anim),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(key: ValueKey(_index), child: _body()),
                  ),
                ),
              ),
            ],
          ),
          floatingActionButton: _index >= 4
              ? null
              : TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutBack,
                  builder: (context, t, child) => Transform.scale(scale: t, child: child),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FloatingActionButton.small(
                        key: const ValueKey('voice-fab'),
                        heroTag: 'voice',
                        tooltip: 'Add a task by voice',
                        onPressed: _voiceAdd,
                        child: const Icon(Icons.mic_rounded),
                      ),
                      const SizedBox(height: 12),
                      FloatingActionButton.extended(
                        heroTag: 'task',
                        isExtended: _fabExtended,
                        onPressed: () => showTaskForm(context),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('New task'),
                      ),
                    ],
                  ),
                ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() {
              _index = i;
              _fabExtended = true;
            }),
            destinations: [
              const NavigationDestination(
                  icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today_rounded), label: 'Today'),
              const NavigationDestination(
                  icon: Icon(Icons.event_outlined), selectedIcon: Icon(Icons.event_rounded), label: 'Next'),
              NavigationDestination(
                icon: Badge(isLabelVisible: missedCount > 0, label: Text('$missedCount'), child: const Icon(Icons.alarm_off_outlined)),
                selectedIcon: Badge(isLabelVisible: missedCount > 0, label: Text('$missedCount'), child: const Icon(Icons.alarm_off_rounded)),
                label: 'Missed',
              ),
              const NavigationDestination(
                  icon: Icon(Icons.done_all_rounded), selectedIcon: Icon(Icons.done_all_rounded), label: 'Done'),
              const NavigationDestination(
                  icon: Icon(Icons.flag_outlined), selectedIcon: Icon(Icons.flag_rounded), label: 'Goals'),
              const NavigationDestination(
                  icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'Settings'),
            ],
          ),
        );
      },
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.done, required this.total, required this.overdue});
  final int done, total, overdue;

  @override
  Widget build(BuildContext context) {
    final pct = total == 0 ? 0.0 : done / total;
    final String headline = total == 0 ? 'A clear day' : '$done of $total done';
    final String sub = total == 0
        ? 'Nothing planned today — add a task.'
        : done == total
            ? 'All done for today 🎉'
            : '${total - done} left for today';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [BoxShadow(color: AppColors.blue.withValues(alpha: 0.35), blurRadius: 22, offset: const Offset(0, 10))],
      ),
      child: Row(
        children: [
          ProgressRing(value: pct, label: '${(pct * 100).round()}%'),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text(headline,
                      key: ValueKey(headline),
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 4),
                Text(sub, style: TextStyle(color: Colors.white.withValues(alpha: 0.9))),
                if (overdue > 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20)),
                    child: Text('$overdue overdue',
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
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

/// Shown in the Tomorrow section once planning time has come and tomorrow is still empty.
class PlanTomorrowCard extends StatelessWidget {
  const PlanTomorrowCard({super.key, required this.onSpeak, required this.onType});
  final VoidCallback onSpeak, onType;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = AppColors.tomorrow(Theme.of(context).brightness);
    return FadeSlideIn(
      child: Container(
        key: const ValueKey('plan-card'),
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: tone.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.edit_calendar_rounded, color: tone),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Plan tomorrow',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Nothing is lined up for tomorrow yet. Add it now while it’s fresh.',
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('plan-speak'),
                    onPressed: onSpeak,
                    icon: const Icon(Icons.mic_rounded),
                    label: const Text('Speak'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('plan-type'),
                    onPressed: onType,
                    icon: const Icon(Icons.keyboard_alt_outlined),
                    label: const Text('Type'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

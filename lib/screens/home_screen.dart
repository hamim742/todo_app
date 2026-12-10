import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../utils/bangla_calendar.dart';
import '../models/models.dart';
import '../theme.dart';
import '../services/analytics.dart';
import '../services/device_platform.dart';
import '../services/planning.dart';
import '../utils/dates.dart';
import '../utils/voice_parser.dart';
import '../widgets/common.dart';
import '../widgets/sync_status.dart';
import 'alarm_reliability_screen.dart';
import 'completed_view.dart';
import 'onboarding.dart';
import 'prayer_times_screen.dart';
import 'ramadan_screen.dart';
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

  /// Tabs are identified by a stable id (also what `appState.tabRequest` carries): 0 Today, 1 Upcoming, 2 Goals,
  /// 3 Settings, 4 Prayer. The bar shows them as Today · Upcoming · Prayer · Goals · Settings; Prayer only while the
  /// prayer features are on. "Missed" lives at the top of Today; "Completed" opens from Today's app bar.
  static const tabToday = 0,
      tabUpcoming = 1,
      tabGoals = 2,
      tabSettings = 3,
      tabPrayer = 4;

  static String _title(int id) => switch (id) {
    tabToday => tr('Today', 'আজ'),
    tabUpcoming => tr('Upcoming', 'সামনে'),
    tabGoals => tr('Goals', 'লক্ষ্য'),
    tabPrayer => tr('Prayer', 'নামাজ'),
    _ => tr('Settings', 'সেটিংস'),
  };

  List<int> get _visibleTabs => [
    tabToday,
    tabUpcoming,
    if (appState.prayerTimesEnabled) tabPrayer,
    tabGoals,
    tabSettings,
  ];

  /// The tab on screen; falls back to Today when the Prayer tab was just switched off.
  int get _tab => _visibleTabs.contains(_index) ? _index : tabToday;

  void _openMissed() =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const MissedScreen()));

  void _openCompleted() => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const CompletedScreen()));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appState.tabRequest.addListener(_onTabRequest);
    appState.planPending.addListener(_onPlanPending);
    appState.syncNotice.addListener(_onSyncNotice);
    // a cold start from a "plan tomorrow" notification: handle it once the first frame is up
    WidgetsBinding.instance.addPostFrameCallback((_) => _onPlanPending());
    // brand-new install: the welcome tour opens over the Today screen (once)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (appState.onboardingPending && mounted) showOnboarding(context);
    });
    // opened from a home-screen widget
    WidgetsBinding.instance.addPostFrameCallback((_) => _onWidgetAction());
  }

  bool _planFlowOpen = false;

  /// A tap on a home-screen widget: "+ New" opens the new-task form, the prayer widget its screen, the rest Today.
  Future<void> _onWidgetAction() async {
    final a = await DevicePlatform.instance.takeWidgetAction();
    if (a == null || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _index = 0);
    if (a == 'new_task') {
      await showTaskForm(context);
    } else if (a == 'prayer') {
      final r = appState.ramadan();
      if (appState.ramadanEnabled && r.isOn) {
        openRamadan(context);
      } else {
        openPrayerTimes(context);
      }
    }
  }

  /// The server refused a change that was waiting to sync: say so once, gently.
  void _onSyncNotice() {
    final m = appState.syncNotice.value;
    if (m == null || !mounted) return;
    appState.syncNotice.value = null;
    showToast(m, error: true);
  }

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
    final base =
        spoken ??
        const ParsedVoice(
          title: '',
          dueAt: null,
          remindBefore: null,
          repeat: null,
          priority: null,
          language: 'en',
        );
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
    if (_visibleTabs.contains(i) && mounted) setState(() => _index = i);
    if (i >= 0) {
      appState.tabRequest.value =
          -1; // consume, so the same tab can be requested again
    }
  }

  @override
  void dispose() {
    appState.tabRequest.removeListener(_onTabRequest);
    appState.planPending.removeListener(_onPlanPending);
    appState.syncNotice.removeListener(_onSyncNotice);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back in the foreground: pick up changes quietly (also re-derives "missed").
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(Analytics.instance.flush()); // send the usage counts (if the user opted in) before going to the background
    }
    if (state == AppLifecycleState.resumed) {
      // "Done" pressed on an alarm while we were away goes first, so the refresh carries it
      appState.applyPendingDone().whenComplete(
        () => appState.refresh(silent: true),
      );
      appState.recheckEmailVerification(); // confirmed in the e-mail on the website → drop the reminder
      _onWidgetAction();
    }
  }

  // ---------------------------------------------------------------- helpers
  Widget _card(Task t, int i) => TaskCard(
    key: ValueKey(t.id),
    task: t,
    busy: appState.busyIds.contains(t.id),
    index: i,
  );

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
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  // ---------------------------------------------------------------- Today
  String _calendarLine(DateTime now) {
    final b = toBanglaDate(now);
    final h = toHijriDate(now, adjustDays: appState.hijriAdjust);
    return tr(
      '${b.latin} · ${h.latin} (approx.)',
      '${b.bangla} বঙ্গাব্দ · ${h.bangla} হিজরি (আনুমানিক)',
    );
  }

  /// ", Rina" after the greeting once the user told us their name (the default "Guest" is not a name).
  String _firstName() {
    final name = (appState.user?.name ?? '').trim();
    if (name.isEmpty || name == 'Guest') return '';
    return ', ${name.split(RegExp(r'\s+')).first}';
  }

  /// One-time card on Today for phones known to stop background alarms: points to Settings → Alarm reliability.
  Widget _alarmNudge() => ValueListenableBuilder<bool>(
    valueListenable: appState.alarmNudge,
    builder: (context, show, _) {
      if (!show) return const SizedBox.shrink();
      final scheme = Theme.of(context).colorScheme;
      return FadeSlideIn(
        child: Container(
          key: const ValueKey('alarm-nudge'),
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          decoration: BoxDecoration(
            color: AppColors.amber.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.amber.withValues(alpha: 0.5)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.alarm_rounded,
                  color: AppColors.warn(Theme.of(context).brightness),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'Make sure your alarms ring',
                        'অ্যালার্ম যেন ঠিকমতো বাজে',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr(
                        'Your phone may stop Shomoymoto in the background. A 2-minute check fixes it.',
                        'আপনার ফোন ব্যাকগ্রাউন্ডে সময়মতো বন্ধ করে দিতে পারে। ২ মিনিটের একটা চেকেই ঠিক হয়ে যায়।',
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('alarm-nudge-open'),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 36),
                        alignment: Alignment.centerLeft,
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AlarmReliabilityScreen(),
                        ),
                      ),
                      child: Text(tr('Check now', 'এখনই দেখুন')),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('alarm-nudge-close'),
                tooltip: tr('Dismiss', 'পরে দেখব'),
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: appState.dismissAlarmNudge,
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _todayTab() {
    final now = DateTime.now();
    final today = appState.today;
    final todayOpen = today.where((t) => !t.isMissed).toList();
    final tomorrow = appState.tomorrow;
    final b = Theme.of(context).brightness;
    final overdue = appState.missed;
    final done = today.where((t) => t.completed).length;
    var idx = 1;

    return _scroll([
      FadeSlideIn(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${greeting(now)}${_firstName()} 👋',
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                longDate(now),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              // বঙ্গাব্দ + approximate হিজরি date — part of being Bangla-first
              Text(
                _calendarLine(now),
                key: const ValueKey('calendar-line'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      FadeSlideIn(
        index: 1,
        child: GestureDetector(
          key: const ValueKey('progress-card'),
          onTap: _openCompleted, // the progress card leads to what was finished
          child: _ProgressCard(
            done: done,
            total: today.length,
            overdue: overdue.length,
          ),
        ),
      ),
      if (appState.showRamadan)
        const FadeSlideIn(index: 2, child: RamadanCard()),
      _alarmNudge(),
      if (overdue.isNotEmpty) ...[
        SectionHeader(
          title: tr('Overdue', 'সময় পেরিয়ে গেছে'),
          color: AppColors.danger(Theme.of(context).brightness),
          icon: Icons.warning_amber_rounded,
          count: overdue.length,
          onTap: _openMissed,
        ),
        for (final t in overdue.take(3)) _card(t, idx++),
        if (overdue.length > 3)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.danger(Theme.of(context).brightness),
              ),
              onPressed: _openMissed,
              child: Text(
                tr(
                  'See all ${overdue.length} overdue',
                  'সময় পেরোনো ${bnDigits('${overdue.length}')}টি কাজ দেখুন',
                ),
              ),
            ),
          ),
      ],
      SectionHeader(
        title: tr('Today', 'আজ'),
        color: AppColors.today(b),
        icon: Icons.today_rounded,
        count: todayOpen.length,
      ),
      if (todayOpen.isEmpty)
        _inlineEmpty(
          today.isEmpty
              ? tr('Nothing planned for today.', 'আজকের জন্য কোনো কাজ নেই।')
              : tr('All clear — nice work!', 'সব শেষ — দারুণ!'),
        ),
      for (final t in todayOpen) _card(t, idx++),
      SectionHeader(
        title: tr('Tomorrow', 'আগামীকাল'),
        color: AppColors.tomorrow(b),
        icon: Icons.wb_twilight_rounded,
        count: tomorrow.length,
        chip: shortDate(now.add(const Duration(days: 1))),
      ),
      if (tomorrow.isEmpty)
        showPlanCard(
              now: now,
              settings: appState.planning,
              tomorrowCount: tomorrow.length,
            )
            ? PlanTomorrowCard(
                onSpeak: _planTomorrow,
                onType: () => _openPlanForm(null),
              )
            : _inlineEmpty(
                tr(
                  'Nothing planned for tomorrow yet.',
                  'আগামীকালের জন্য এখনো কোনো কাজ নেই।',
                ),
              ),
      for (final t in tomorrow) _card(t, idx++),
    ]);
  }

  // ---------------------------------------------------------------- Upcoming (grouped by day)
  Widget _upcomingTab() {
    final tasks = appState.upcoming;
    if (tasks.isEmpty) {
      return _scroll([
        EmptyState(
          icon: Icons.event_available_rounded,
          title: tr('Nothing coming up', 'সামনে কোনো কাজ নেই'),
          message: tr(
            'Plan something — tap “New task”.',
            '“নতুন কাজ” চেপে কিছু যোগ করুন।',
          ),
        ),
      ]);
    }
    final now = DateTime.now();
    final children = <Widget>[];
    var idx = 0;
    int? lastDiff;
    for (final t in tasks) {
      final diff = dayDiff(t.dueAt, now);
      if (diff != lastDiff) {
        lastDiff = diff;
        final section = sectionFor(t.dueAt, missed: false, now: now);
        final count = tasks.where((x) => dayDiff(x.dueAt, now) == diff).length;
        children.add(
          SectionHeader(
            title: relativeDay(t.dueAt, now),
            color: sectionColor(section, Theme.of(context).brightness),
            icon: section == DaySection.tomorrow
                ? Icons.wb_twilight_rounded
                : (section == DaySection.today
                      ? Icons.today_rounded
                      : Icons.calendar_month_rounded),
            count: count,
          ),
        );
      }
      children.add(_card(t, idx++));
    }
    return _scroll(children);
  }

  Widget _body() {
    if (_tab == tabToday || _tab == tabUpcoming) {
      if (!appState.firstLoadDone) {
        if (appState.error != null) {
          return _scroll([
            EmptyState(
              icon: Icons.cloud_off_rounded,
              title: tr("Couldn't load your tasks", 'আপনার কাজগুলো আনা যায়নি'),
              message: appState.error!,
              action: FilledButton.icon(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr('Try again', 'আবার চেষ্টা করুন')),
              ),
            ),
          ]);
        }
        return const SkeletonList();
      }
    }
    return switch (_tab) {
      tabToday => _todayTab(),
      tabUpcoming => _upcomingTab(),
      tabPrayer => const PrayerTimesView(inTab: true),
      tabGoals => const GoalsView(),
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
              child: Text(_title(_tab), key: ValueKey(_tab)),
            ),
            actions: [
              if (_tab == tabToday)
                IconButton(
                  key: const ValueKey('open-completed'),
                  tooltip: tr('Completed tasks', 'শেষ করা কাজ'),
                  icon: const Icon(Icons.task_alt_rounded),
                  onPressed: _openCompleted,
                ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: appState.loading
                    ? const Padding(
                        key: ValueKey('spin'),
                        padding: EdgeInsets.all(16),
                        child: SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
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
                child: const SyncStatusBar(),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child: (appState.error != null && appState.firstLoadDone)
                    ? MaterialBanner(
                        content: Text(appState.error!),
                        leading: const Icon(Icons.wifi_off_rounded),
                        actions: [
                          TextButton(
                            onPressed: _refresh,
                            child: Text(tr('Retry', 'আবার চেষ্টা')),
                          ),
                        ],
                      )
                    : const SizedBox(width: double.infinity),
              ),
              Expanded(
                child: NotificationListener<UserScrollNotification>(
                  onNotification: (n) {
                    if (n.depth != 0) return false;
                    final extend = n.direction != ScrollDirection.reverse;
                    if (extend != _fabExtended) {
                      setState(() => _fabExtended = extend);
                    }
                    return false;
                  },
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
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
                    child: KeyedSubtree(key: ValueKey(_tab), child: _body()),
                  ),
                ),
              ),
            ],
          ),
          floatingActionButton: _tab != tabToday && _tab != tabUpcoming
              ? null
              : TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutBack,
                  builder: (context, t, child) =>
                      Transform.scale(scale: t, child: child),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FloatingActionButton.small(
                        key: const ValueKey('voice-fab'),
                        heroTag: 'voice',
                        tooltip: tr('Add a task by voice', 'বলে কাজ যোগ করুন'),
                        onPressed: _voiceAdd,
                        child: const Icon(Icons.mic_rounded),
                      ),
                      const SizedBox(height: 12),
                      FloatingActionButton.extended(
                        heroTag: 'task',
                        isExtended: _fabExtended,
                        onPressed: () => showTaskForm(context),
                        icon: const Icon(Icons.add_rounded),
                        label: Text(tr('New task', 'নতুন কাজ')),
                      ),
                    ],
                  ),
                ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _visibleTabs.indexOf(_tab),
            onDestinationSelected: (i) => setState(() {
              _index = _visibleTabs[i];
              _fabExtended = true;
            }),
            destinations: [
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: missedCount > 0,
                  label: Text(n(missedCount)),
                  child: const Icon(Icons.today_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: missedCount > 0,
                  label: Text(n(missedCount)),
                  child: const Icon(Icons.today_rounded),
                ),
                label: tr('Today', 'আজ'),
              ),
              NavigationDestination(
                icon: Icon(Icons.event_outlined),
                selectedIcon: Icon(Icons.event_rounded),
                label: tr('Next', 'সামনে'),
              ),
              if (appState.prayerTimesEnabled)
                NavigationDestination(
                  key: const ValueKey('tab-prayer'),
                  icon: const Icon(Icons.mosque_outlined),
                  selectedIcon: const Icon(Icons.mosque_rounded),
                  label: tr('Prayer', 'নামাজ'),
                ),
              NavigationDestination(
                icon: Icon(Icons.flag_outlined),
                selectedIcon: Icon(Icons.flag_rounded),
                label: tr('Goals', 'লক্ষ্য'),
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings_rounded),
                label: tr('Settings', 'সেটিংস'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.done,
    required this.total,
    required this.overdue,
  });
  final int done, total, overdue;

  @override
  Widget build(BuildContext context) {
    final pct = total == 0 ? 0.0 : done / total;
    final String headline = total == 0
        ? tr('A clear day', 'আজকের দিনটা ফাঁকা')
        : tr(
            '$done of $total done',
            '${bnDigits('$total')}টির মধ্যে ${bnDigits('$done')}টি শেষ',
          );
    final String sub = total == 0
        ? tr(
            'Nothing planned today — add a task.',
            'আজ কোনো কাজ রাখা নেই — একটা যোগ করুন।',
          )
        : done == total
        ? tr('All done for today 🎉', 'আজকের সব কাজ শেষ 🎉')
        : tr(
            '${total - done} left for today',
            'আজ আরও ${bnDigits('${total - done}')}টি বাকি',
          );
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(20),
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
      child: Row(
        children: [
          ProgressRing(value: pct, label: n('${(pct * 100).round()}%')),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text(
                    headline,
                    key: ValueKey(headline),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  sub,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.9)),
                ),
                if (overdue > 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      tr(
                        '$overdue overdue',
                        '${bnDigits('$overdue')}টি সময় পেরিয়েছে',
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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
  const PlanTomorrowCard({
    super.key,
    required this.onSpeak,
    required this.onType,
  });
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
                  child: Text(
                    tr('Plan tomorrow', 'আগামীকালের প্ল্যান'),
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'Nothing is lined up for tomorrow yet. Add it now while it’s fresh.',
                'আগামীকালের জন্য এখনো কিছু ঠিক করা নেই। মনে থাকতে থাকতেই এখন যোগ করে ফেলুন।',
              ),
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
                    label: Text(tr('Speak', 'বলুন')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('plan-type'),
                    onPressed: onType,
                    icon: const Icon(Icons.keyboard_alt_outlined),
                    label: Text(tr('Type', 'লিখুন')),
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

/// "Missed": every task whose time passed without being ticked off. Opens from the Today tab.
class MissedScreen extends StatelessWidget {
  const MissedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final danger = AppColors.danger(Theme.of(context).brightness);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Missed', 'মিস হয়েছে'))),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final tasks = appState.missed;
          return RefreshIndicator(
            onRefresh: appState.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 48),
              children: [
                if (tasks.isEmpty)
                  EmptyState(
                    icon: Icons.celebration_rounded,
                    title: tr('Nothing missed', 'কিছুই মিস হয়নি'),
                    message: tr(
                      'You are right on track. Great job!',
                      'আপনি ঠিক পথেই আছেন। দারুণ!',
                    ),
                  )
                else ...[
                  FadeSlideIn(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.rose.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline_rounded, color: danger),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tr(
                                '${tasks.length} task${tasks.length == 1 ? '' : 's'} slipped by. Finish them any time and they move to Completed.',
                                '${bnDigits('${tasks.length}')}টি কাজের সময় পেরিয়ে গেছে। যেকোনো সময় শেষ করলে সেগুলো “শেষ করা কাজ”-এ চলে যাবে।',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (var i = 0; i < tasks.length; i++)
                    TaskCard(
                      key: ValueKey(tasks[i].id),
                      task: tasks[i],
                      busy: appState.busyIds.contains(tasks[i].id),
                      index: i + 1,
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// "Completed": streak, weekly chart and finished tasks. Opens from the Today tab.
class CompletedScreen extends StatelessWidget {
  const CompletedScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Completed', 'শেষ করা কাজ'))),
    body: ListenableBuilder(
      listenable: appState,
      builder: (context, _) => const CompletedView(),
    ),
  );
}

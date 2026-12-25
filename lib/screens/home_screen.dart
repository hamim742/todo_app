import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show HapticFeedback;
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
import 'expenses_screen.dart';
import 'ledger_screen.dart';
import 'notes_screen.dart';
import 'onboarding.dart';
import 'prayer_times_screen.dart';
import 'ramadan_screen.dart';
import 'goals_view.dart';
import 'ibadat_screen.dart';
import 'settings_view.dart';
import 'task_form.dart';
import 'voice_sheet.dart';
import 'task_tile.dart';
import '../utils/task_status.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _index = 0;
  bool _fabExtended = true;

  /// Tabs are identified by a stable id (also what `appState.tabRequest` carries): 0 Today, 1 Upcoming, 2 Goals,
  /// 3 Settings, 4 Ibadat. The bar shows them as Today · Upcoming · Ibadat · Goals · Settings. Ibadat is always
  /// there (prayer times open from its card). "Missed" lives at the top of Today; "Completed" opens from Today's
  /// app bar.
  static const tabToday = 0,
      tabUpcoming = 1,
      tabGoals = 2,
      tabSettings = 3,
      tabIbadat = 4;

  static String _title(int id) => switch (id) {
    tabToday => tr('Today', 'আজ'),
    tabUpcoming => tr('Upcoming', 'সামনে'),
    tabGoals => tr('Goals', 'লক্ষ্য'),
    tabIbadat => tr('Ibadat', 'ইবাদত'),
    _ => tr('Settings', 'সেটিংস'),
  };

  List<int> get _visibleTabs => const [
    tabToday,
    tabUpcoming,
    tabIbadat,
    tabGoals,
    tabSettings,
  ];

  /// The tab on screen (Today for an unknown id).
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
      appState
          .refreshExactAlarmBanner(); // back from the exact-alarm settings page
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
  /// A shortcut to the household money tracker (bazar, rent, other costs).
  Widget _expensesCard() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: const ValueKey('expenses-card'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => openExpenses(context),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.done(Theme.of(context).brightness)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.account_balance_wallet_rounded,
                    color: AppColors.done(Theme.of(context).brightness),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Expenses', 'হিসাব'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        tr(
                          'Bazar, rent and other costs · see the total',
                          'বাজার, বাসা ভাড়া ও অন্য খরচ · মোট হিসাব দেখুন',
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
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

  /// "Allow exact alarms" (Android 13+ new installs): without it every alarm may ring minutes late. Shown instead
  /// of the brand nudge below while it is up.
  Widget _exactAlarmBanner() {
    final scheme = Theme.of(context).colorScheme;
    return FadeSlideIn(
      child: Container(
        key: const ValueKey('exact-banner'),
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        decoration: BoxDecoration(
          color: AppColors.amber.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.amber.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            Icon(
              Icons.alarm_off_rounded,
              color: AppColors.warn(Theme.of(context).brightness),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                key: const ValueKey('exact-banner-open'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => DevicePlatform.instance.openExactAlarmSettings(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          'Allow alarms to ring on time',
                          'ঠিক সময়ে বাজাতে অনুমতি দিন',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr(
                          'Without it, reminders may ring a few minutes late. Tap and turn on “Alarms & reminders”.',
                          'অনুমতি না দিলে রিমাইন্ডার কয়েক মিনিট দেরিতে বাজতে পারে। চাপুন, তারপর “Alarms & reminders / অ্যালার্ম ও রিমাইন্ডার” চালু করুন।',
                        ),
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('exact-banner-close'),
              tooltip: tr('Dismiss', 'পরে দেখব'),
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: appState.dismissExactAlarmBanner,
            ),
          ],
        ),
      ),
    );
  }

  Widget _alarmNudge() => ValueListenableBuilder<bool>(
    valueListenable: appState.exactAlarmBanner,
    builder: (context, exact, _) =>
        exact ? _exactAlarmBanner() : _brandAlarmNudge(),
  );

  Widget _brandAlarmNudge() => ValueListenableBuilder<bool>(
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
                        'Your phone may stop Gochano Life in the background. A 2-minute check fixes it.',
                        'আপনার ফোন ব্যাকগ্রাউন্ডে গোছানো লাইফ বন্ধ করে দিতে পারে। ২ মিনিটের একটা চেকেই ঠিক হয়ে যায়।',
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

  /// The next task still to do today: the first one due from now on, else the earliest open one.
  Task? _nextUp(List<Task> todayOpen, DateTime now) {
    final open = todayOpen.where((t) => !t.completed).toList()
      ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
    if (open.isEmpty) return null;
    return open.firstWhere(
      (t) => !t.dueAt.isBefore(now),
      orElse: () => open.first,
    );
  }

  /// Time-of-day icon + tint for the greeting.
  (IconData, Color) _dayIcon(DateTime now) {
    if (now.hour < 5 || now.hour >= 21) {
      return (Icons.nights_stay_rounded, AppColors.blue);
    }
    if (now.hour < 12) return (Icons.wb_twilight_rounded, AppColors.amber);
    if (now.hour < 17) return (Icons.wb_sunny_rounded, AppColors.amber);
    return (Icons.wb_twilight_rounded, AppColors.rose);
  }

  Widget _dateChip(IconData icon, Widget text) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.primary),
          const SizedBox(width: 6),
          Flexible(child: text),
        ],
      ),
    );
  }

  /// "Good afternoon" + the name, then today's date in two quiet chips (Gregorian · বঙ্গাব্দ/হিজরি).
  Widget _header(DateTime now) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, tint) = _dayIcon(now);
    final name = _firstName().replaceFirst(', ', '');
    final chipStyle = TextStyle(
      fontSize: 12.5,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: tint, size: 25),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      greeting(now),
                      key: const ValueKey('greeting'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                    if (name.isNotEmpty)
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _dateChip(
                Icons.calendar_today_rounded,
                Text(longDate(now), style: chipStyle),
              ),
              // বঙ্গাব্দ + approximate হিজরি date — part of being Bangla-first
              _dateChip(
                Icons.nightlight_round,
                Text(
                  _calendarLine(now),
                  key: const ValueKey('calendar-line'),
                  style: chipStyle,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _todayTab() {
    final now = DateTime.now();
    final today = appState.today;
    // a snoozed task is not "missed": it stays in Today (with its amber snooze chip), even one from an earlier day
    final todayOpen = [
      ...appState.tasks.where(
        (t) => t.isSnoozed(now) && dayDiff(t.dueAt, now) < 0,
      ),
      ...today.where((t) => !t.isMissedNow),
    ];
    final tomorrow = appState.tomorrow;
    final b = Theme.of(context).brightness;
    final overdue = appState.missed;
    final done = today.where((t) => t.completed).length;
    var idx = 1;

    return _scroll([
      FadeSlideIn(child: _header(now)),
      FadeSlideIn(
        index: 1,
        child: GestureDetector(
          key: const ValueKey('progress-card'),
          onTap: _openCompleted, // the progress card leads to what was finished
          child: _ProgressCard(
            done: done,
            total: today.length,
            overdue: overdue.length,
            next: _nextUp(todayOpen, now),
          ),
        ),
      ),
      if (appState.showRamadan)
        const FadeSlideIn(index: 2, child: RamadanCard()),
      _alarmNudge(),
      FadeSlideIn(index: 2, child: _expensesCard()),
      const FadeSlideIn(index: 2, child: LedgerCard()),
      if (appState.notes.any((x) => x.pinned))
        const FadeSlideIn(index: 2, child: PinnedNotesCard()),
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
      tabIbadat => const IbadatScreen(inTab: true),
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
        // Back on another tab goes to Today first; Back on Today leaves the app as before.
        return PopScope(
          canPop: _tab == tabToday,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || !mounted) return;
            HapticFeedback.selectionClick();
            setState(() {
              _index = tabToday;
              _fabExtended = true;
            });
          },
          child: Scaffold(
            appBar: AppBar(
              title: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(_title(_tab), key: ValueKey(_tab)),
              ),
              actions: [
                if (_tab == tabToday)
                  IconButton(
                    key: const ValueKey('open-expenses'),
                    tooltip: tr('Expenses', 'হিসাব'),
                    icon: const Icon(Icons.account_balance_wallet_rounded),
                    onPressed: () => openExpenses(context),
                  ),
                if (_tab == tabToday)
                  IconButton(
                    key: const ValueKey('open-ledger'),
                    tooltip: tr('Lending / Loans', 'ধার-দেনা'),
                    icon: const Icon(Icons.handshake_rounded),
                    onPressed: () => openLedger(context),
                  ),
                if (_tab == tabToday)
                  IconButton(
                    key: const ValueKey('open-notes'),
                    tooltip: tr('Notes', 'নোট'),
                    icon: const Icon(Icons.sticky_note_2_rounded),
                    onPressed: () => openNotes(context),
                  ),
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
                    child: MediaQuery.sizeOf(context).width < 400
                        ? _NarrowFab(
                            extended: _fabExtended,
                            onNew: () => showTaskForm(context),
                            onVoice: _voiceAdd,
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              FloatingActionButton.small(
                                key: const ValueKey('voice-fab'),
                                heroTag: 'voice',
                                tooltip: tr(
                                  'Add a task by voice',
                                  'বলে কাজ যোগ করুন',
                                ),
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
                NavigationDestination(
                  key: const ValueKey('tab-ibadat'),
                  icon: const Icon(Icons.mosque_outlined),
                  selectedIcon: const Icon(Icons.mosque_rounded),
                  label: tr('Ibadat', 'ইবাদত'),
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
          ),
        );
      },
    );
  }
}

/// Phones narrower than 400dp: one button instead of two stacked ones — "+ নতুন কাজ" with the microphone
/// inside it, so the pair doesn't cover the last task on the list.
class _NarrowFab extends StatelessWidget {
  const _NarrowFab({
    required this.extended,
    required this.onNew,
    required this.onVoice,
  });
  final bool extended;
  final VoidCallback onNew, onVoice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = scheme.onPrimaryContainer;
    return Material(
      key: const ValueKey('narrow-fab'),
      color: scheme.primaryContainer,
      elevation: 3,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 56,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              key: const ValueKey('new-task-fab'),
              onTap: onNew,
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 16,
                  end: extended ? 14 : 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_rounded,
                      color: fg,
                      // shrunk to "+" while scrolling: screen readers still hear what it does
                      semanticLabel: extended
                          ? null
                          : tr('New task', 'নতুন কাজ'),
                    ),
                    if (extended) ...[
                      const SizedBox(width: 8),
                      Text(
                        tr('New task', 'নতুন কাজ'),
                        style: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(color: fg, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Container(width: 1, height: 28, color: fg.withValues(alpha: 0.25)),
            IconButton(
              key: const ValueKey('voice-fab'),
              tooltip: tr('Add a task by voice', 'বলে কাজ যোগ করুন'),
              onPressed: onVoice,
              color: fg,
              icon: const Icon(Icons.mic_rounded),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.done,
    required this.total,
    required this.overdue,
    this.next,
  });
  final int done, total, overdue;

  /// The next task still to do today (shown as a "Next up" row), if any.
  final Task? next;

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
        ? tr('All done for today', 'আজকের সব কাজ শেষ')
        : tr(
            '${total - done} left for today',
            'আজ আরও ${bnDigits('${total - done}')}টি বাকি',
          );
    final allDone = total > 0 && done == total;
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
            Positioned(
              right: -40,
              top: -50,
              child: _HeroDisc(size: 160, alpha: 0.09),
            ),
            Positioned(
              left: -50,
              bottom: -64,
              child: _HeroDisc(size: 170, alpha: 0.06),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                        child: ProgressRing(
                          value: pct,
                          label: n('${(pct * 100).round()}%'),
                        ),
                      ),
                      const SizedBox(width: 16),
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
                                  height: 1.2,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                if (allDone) ...[
                                  const Icon(
                                    Icons.celebration_rounded,
                                    size: 16,
                                    color: Color(0xFFFFD166),
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Flexible(
                                  child: Text(
                                    sub,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.9,
                                      ),
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              ],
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
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.warning_amber_rounded,
                                      size: 14,
                                      color: Color(0xFFFFD166),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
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
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (next != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      key: const ValueKey('next-up'),
                      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.schedule_rounded,
                            size: 19,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${tr('Next up', 'পরের কাজ')}\n',
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.75,
                                      ),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  TextSpan(
                                    text: next!.title,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            timeLabel(next!.dueAt),
                            maxLines: 1,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroDisc extends StatelessWidget {
  const _HeroDisc({required this.size, required this.alpha});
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

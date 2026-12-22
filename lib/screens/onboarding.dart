import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../services/analytics.dart';
import '../services/device_platform.dart';
import '../services/notification_service.dart';
import '../theme.dart';
import '../widgets/analytics_opt_in.dart';
import '../utils/voice_parser.dart';
import 'voice_sheet.dart';

/// The first-run welcome tour (mirrors the website): language → name → notifications & alarms → first task by voice.
/// Every step can be skipped; finishing or skipping marks it done so it never shows again. Settings can reopen it.
Future<void> showOnboarding(BuildContext context) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    opaque: true,
    fullscreenDialog: true,
    transitionDuration: const Duration(milliseconds: 350),
    reverseTransitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, _, _) => const OnboardingScreen(),
    transitionsBuilder: (_, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: child,
    ),
  ),
);

const _total = 4;

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with WidgetsBindingObserver {
  int _step = 0;
  bool _forward = true;

  // step 1 — name
  late final TextEditingController _name;
  bool _savingName = false;

  // step 2 — permissions
  ({bool? notifications, bool? exactAlarms}) _perm = (
    notifications: null,
    exactAlarms: null,
  );
  bool? _batteryOk;
  bool _notifAsked = false, _notifBusy = false;

  // step 3 — first task
  final _task = TextEditingController();
  final _taskFocus = FocusNode();
  bool _creating = false;
  String? _taskError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final n = appState.user?.name ?? '';
    _name = TextEditingController(text: n == 'Guest' ? '' : n);
    _loadPerm();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _name.dispose();
    _task.dispose();
    _taskFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadPerm(); // back from system settings
    }
  }

  Future<void> _loadPerm() async {
    final p = await NotificationService.instance.permissionStatus();
    final b = await DevicePlatform.instance.batteryOptimizationIgnored();
    if (mounted) {
      setState(() {
        _perm = p;
        _batteryOk = b;
      });
    }
  }

  // ------------------------------------------------------------------ navigation
  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _forward = step > _step;
      _step = step;
    });
  }

  Future<void> _close({bool toToday = false, bool skipped = false}) async {
    await appState.completeOnboarding(skipped: skipped);
    await Analytics.instance.markAsked();
    if (!mounted) return;
    if (toToday) appState.tabRequest.value = 0;
    Navigator.of(context).pop();
  }

  void _back() => _step == 0 ? _close(skipped: true) : _go(_step - 1);

  // ------------------------------------------------------------------ actions
  Future<void> _saveName() async {
    final clean = _name.text.trim();
    if (clean.isNotEmpty && clean != appState.user?.name) {
      setState(() => _savingName = true);
      final err = await appState.updateName(clean);
      if (!mounted) return;
      setState(() => _savingName = false);
      if (err != null) {
        // keep going: the name can be set later in Settings
        showToast(err, error: true);
      }
    }
    _go(2);
  }

  Future<void> _askNotifications() async {
    setState(() => _notifBusy = true);
    await appState.askNotificationsNow();
    await _loadPerm();
    if (mounted) {
      setState(() {
        _notifBusy = false;
        _notifAsked = true;
      });
    }
  }

  Future<void> _speak() async {
    final spoken = await showVoiceSheet(
      context,
      onTypeInstead: () {
        if (mounted) _taskFocus.requestFocus();
      },
    );
    if (!mounted || spoken == null) return;
    await _create(spoken, viaVoice: true);
  }

  Future<void> _create(ParsedVoice parsed, {bool viaVoice = false}) async {
    final title = parsed.title.trim();
    if (title.isEmpty) return;
    setState(() {
      _creating = true;
      _taskError = null;
    });
    final now = DateTime.now();
    final err = await appState.addTask(
      title: title,
      dueAt:
          parsed.dueAt ?? DateTime(now.year, now.month, now.day, now.hour + 1),
      remindBefore: parsed.remindBefore ?? appState.defaultRemind,
      priority: parsed.priority ?? 'medium',
      repeat: parsed.repeat ?? 'none',
      viaVoice: viaVoice,
    );
    if (!mounted) return;
    setState(() => _creating = false);
    if (err != null) {
      setState(() => _taskError = err);
      return;
    }
    showToast(
      tr(
        'Your first task is added. You\'re all set!',
        'আপনার প্রথম কাজ যোগ হয়েছে। সব প্রস্তুত!',
      ),
    );
    await _close(toToday: true);
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [AppColors.navy, AppColors.blue],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Material(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(28),
                    elevation: 8,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _header(scheme),
                          const SizedBox(height: 14),
                          _progress(scheme),
                          const SizedBox(height: 18),
                          // only the step's content scrolls; the buttons below stay in reach
                          Flexible(
                            child: SingleChildScrollView(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 300),
                                switchInCurve: Curves.easeOutCubic,
                                layoutBuilder: (current, previous) => Stack(
                                  alignment: Alignment.topCenter,
                                  children: [...previous, ?current],
                                ),
                                transitionBuilder: (child, anim) =>
                                    FadeTransition(
                                      opacity: anim,
                                      child: SlideTransition(
                                        position: Tween<Offset>(
                                          begin: Offset(
                                            _forward ? 0.08 : -0.08,
                                            0,
                                          ),
                                          end: Offset.zero,
                                        ).animate(anim),
                                        child: child,
                                      ),
                                    ),
                                child: KeyedSubtree(
                                  key: ValueKey('ob-step-$_step'),
                                  child: _body(scheme),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _footer(scheme),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(ColorScheme scheme) => Row(
    children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.alarm_on_rounded, size: 20, color: scheme.onPrimary),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          tr('Gochano Life', 'গোছানো লাইফ'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
      ),
      const SizedBox(width: 8),
      Text(
        tr('Step ${_step + 1} of $_total', 'ধাপ ${n(_step + 1)}/${n(_total)}'),
        key: const ValueKey('ob-step-label'),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
        ),
      ),
    ],
  );

  Widget _progress(ColorScheme scheme) => Row(
    children: [
      for (var i = 0; i < _total; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOut,
            height: 6,
            decoration: BoxDecoration(
              color: i <= _step ? scheme.primary : scheme.outlineVariant,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ],
    ],
  );

  // ------------------------------------------------------------------ steps
  Widget _intro(
    ColorScheme scheme,
    IconData icon,
    String title,
    String subtitle,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Icon(icon, size: 27, color: scheme.primary),
      ),
      const SizedBox(height: 14),
      Text(
        title,
        key: const ValueKey('ob-title'),
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      Text(
        subtitle,
        style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
      ),
    ],
  );

  Widget _body(ColorScheme scheme) => switch (_step) {
    0 => _languageStep(scheme),
    1 => _nameStep(scheme),
    2 => _permissionsStep(scheme),
    _ => _taskStep(scheme),
  };

  Widget _languageStep(ColorScheme scheme) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _intro(
        scheme,
        Icons.translate_rounded,
        '${tr('Welcome to Gochano Life', 'গোছানো লাইফ-এ স্বাগতম')} 👋',
        tr(
          'You can change this anytime in Settings.',
          'সেটিংসে গিয়ে যেকোনো সময় বদলাতে পারবেন।',
        ),
      ),
      const SizedBox(height: 16),
      Text(
        tr('Choose your language', 'ভাষা বেছে নিন'),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(child: _langTile(scheme, AppLang.bn, 'বাংলা')),
          const SizedBox(width: 10),
          Expanded(child: _langTile(scheme, AppLang.en, 'English')),
        ],
      ),
    ],
  );

  Widget _langTile(ColorScheme scheme, AppLang lang, String label) {
    final selected = appLang.value == lang;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        key: ValueKey('ob-lang-${lang.name}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          appState.setUiLanguage(lang);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              width: 2,
              color: selected ? scheme.primary : scheme.outlineVariant,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: selected ? scheme.primary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  Widget _nameStep(ColorScheme scheme) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _intro(
        scheme,
        Icons.person_rounded,
        tr('What should we call you?', 'আপনাকে কী নামে ডাকব?'),
        tr(
          'We\'ll use it to greet you on the Today screen.',
          'আজকের স্ক্রিনে এই নামে আপনাকে ডাকব।',
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey('ob-name'),
        controller: _name,
        maxLength: 80,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _savingName ? null : _saveName(),
        decoration: InputDecoration(
          hintText: tr('Your name', 'আপনার নাম'),
          counterText: '',
        ),
      ),
    ],
  );

  Widget _permissionsStep(ColorScheme scheme) {
    final notifOn =
        _perm.notifications == true ||
        (_perm.notifications == null && _notifAsked);
    final notifBlocked = _perm.notifications == false && _notifAsked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _intro(
          scheme,
          Icons.notifications_active_rounded,
          tr('Never miss a reminder', 'কোনো রিমাইন্ডার মিস করবেন না'),
          tr(
            'Allow these so Gochano Life can ring your alarm right on time, even when the app is closed.',
            'এগুলো চালু করুন, যাতে অ্যাপ বন্ধ থাকলেও গোছানো লাইফ ঠিক সময়ে অ্যালার্ম বাজাতে পারে।',
          ),
        ),
        // small phones: the battery card is below the fold
        if (MediaQuery.sizeOf(context).height < 760)
          Padding(
            key: const ValueKey('ob-scroll-hint'),
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(
                  Icons.swipe_up_rounded,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tr(
                      'Scroll down — there are more cards below.',
                      'নিচে আরও কার্ড আছে — স্ক্রল করে দেখুন।',
                    ),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        _permCard(
          scheme,
          key: 'ob-notifications',
          icon: Icons.notifications_rounded,
          title: tr('Notifications', 'নোটিফিকেশন'),
          done: notifOn,
          doneText: tr('Notifications are on', 'নোটিফিকেশন চালু আছে'),
          action: tr('Allow notifications', 'নোটিফিকেশন চালু করুন'),
          busy: _notifBusy,
          onAction: notifBlocked
              ? () => DevicePlatform.instance.openAppNotificationSettings()
              : _askNotifications,
          note: notifBlocked
              ? tr(
                  'Notifications are blocked. Open the app settings and allow them.',
                  'নোটিফিকেশন বন্ধ আছে। অ্যাপ সেটিংসে গিয়ে চালু করুন।',
                )
              : null,
        ),
        if (_perm.exactAlarms != null)
          _permCard(
            scheme,
            key: 'ob-exact',
            icon: Icons.alarm_rounded,
            title: tr('Exact alarms', 'ঠিক সময়ে অ্যালার্ম'),
            done: _perm.exactAlarms == true,
            doneText: tr(
              'Exact alarms are allowed',
              'ঠিক সময়ে বাজার অনুমতি আছে',
            ),
            action: tr('Allow exact alarms', 'অ্যালার্ম চালু করুন'),
            onAction: () => DevicePlatform.instance.openExactAlarmSettings(),
            note: _perm.exactAlarms == false
                ? tr(
                    'Without this, reminders may ring a few minutes late. On the next page turn on “Alarms & reminders”.',
                    'এটা ছাড়া রিমাইন্ডার কয়েক মিনিট দেরিতে বাজতে পারে। পরের পাতায় “Alarms & reminders / অ্যালার্ম ও রিমাইন্ডার” চালু করুন।',
                  )
                : null,
          ),
        if (_batteryOk != null)
          _permCard(
            scheme,
            key: 'ob-battery',
            icon: Icons.battery_charging_full_rounded,
            title: tr('Battery', 'ব্যাটারি'),
            done: _batteryOk == true,
            doneText: tr(
              'Gochano Life is not limited',
              'ব্যাটারি সেভার গোছানো লাইফকে আটকাবে না',
            ),
            action: tr('Open battery settings', 'ব্যাটারি সেটিংস খুলুন'),
            onAction: () => DevicePlatform.instance.openBatterySettings(),
            note: _batteryOk == false
                ? tr(
                    'Some phones stop apps to save battery. In battery settings choose “Unrestricted” for Gochano Life (Android 14 and newer), or “Don’t optimise” on older phones.',
                    'কিছু ফোন ব্যাটারি বাঁচাতে অ্যাপ বন্ধ করে দেয়। ব্যাটারি সেটিংসে গোছানো লাইফের জন্য “Unrestricted / সীমাহীন” বেছে নিন (Android ১৪ ও নতুন ফোনে)। পুরোনো ফোনে লেখা থাকে “Don’t optimise / অপটিমাইজ করবেন না”।',
                  )
                : null,
          ),
      ],
    );
  }

  Widget _permCard(
    ColorScheme scheme, {
    required String key,
    required IconData icon,
    required String title,
    required bool done,
    required String doneText,
    required String action,
    required VoidCallback onAction,
    bool busy = false,
    String? note,
  }) {
    final (pillBg, pillFg) = AppColors.softPill(Theme.of(context).brightness);
    return Container(
      key: ValueKey(key),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (done)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_rounded, size: 18, color: pillFg),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      doneText,
                      style: TextStyle(
                        color: pillFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  note,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                key: ValueKey('$key-action'),
                onPressed: busy ? null : onAction,
                child: busy
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : Text(action),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _taskStep(ColorScheme scheme) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _intro(
        scheme,
        Icons.mic_rounded,
        tr('Add your first task', 'প্রথম কাজটা যোগ করুন'),
        tr(
          'Just say it, like “call mom tomorrow at 5 pm”.',
          'শুধু বলুন, যেমন “আগামীকাল বিকাল ৫টায় মাকে ফোন করা”।',
        ),
      ),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: const ValueKey('ob-speak'),
          onPressed: _creating ? null : _speak,
          icon: const Icon(Icons.mic_rounded, size: 20),
          label: Text(tr('Speak your task', 'বলে কাজ যোগ করুন')),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Text(
            tr('or type it', 'অথবা লিখে দিন'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('ob-task-field'),
              controller: _task,
              focusNode: _taskFocus,
              maxLength: 200,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submitText(),
              decoration: InputDecoration(
                hintText: tr(
                  'e.g. Call mom tomorrow at 5 pm',
                  'যেমন: আগামীকাল বিকাল ৫টায় মাকে ফোন',
                ),
                counterText: '',
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const ValueKey('ob-task-add'),
            onPressed: (_task.text.trim().isEmpty || _creating)
                ? null
                : _submitText,
            child: _creating
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : Text(tr('Add task', 'কাজ যোগ করুন')),
          ),
        ],
      ),
      if (_taskError != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            _taskError!,
            style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600),
          ),
        ),
      const AnalyticsOptInCard(),
    ],
  );

  void _submitText() {
    final text = _task.text.trim();
    if (text.isEmpty || _creating) return;
    _create(parseVoiceTask(text));
  }

  // ------------------------------------------------------------------ footer
  Widget _footer(ColorScheme scheme) {
    final primary = switch (_step) {
      0 => FilledButton(
        key: const ValueKey('ob-next'),
        onPressed: () => _go(1),
        child: Text(tr('Continue', 'এগিয়ে যান')),
      ),
      1 => FilledButton(
        key: const ValueKey('ob-next'),
        onPressed: _savingName ? null : _saveName,
        child: _savingName
            ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              )
            : Text(tr('Continue', 'এগিয়ে যান')),
      ),
      2 => FilledButton(
        key: const ValueKey('ob-next'),
        onPressed: () => _go(3),
        child: Text(tr('Continue', 'এগিয়ে যান')),
      ),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?primary,
        Row(
          children: [
            if (_step > 0)
              TextButton.icon(
                key: const ValueKey('ob-back'),
                onPressed: _back,
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: Text(tr('Back', 'পেছনে')),
              ),
            Expanded(
              child: TextButton(
                key: const ValueKey('ob-skip'),
                onPressed: () => _close(skipped: true),
                child: Text(
                  _step == 3
                      ? tr('Skip, I\'ll do it later', 'এখন না, পরে করব')
                      : tr('Skip', 'এড়িয়ে যান'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

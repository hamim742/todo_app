import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../services/alarm_test.dart';
import '../services/device_platform.dart';
import '../services/notification_service.dart';
import '../theme.dart';
import '../utils/alarm_guide.dart';
import '../utils/dates.dart' show shortDate, timeLabel;
import '../widgets/common.dart';

/// Settings → "Alarm reliability": live checks (notifications, exact alarms, battery), **Test my alarm**, and
/// step-by-step settings for the user's phone brand (Tecno, Infinix, Xiaomi … stop background apps by default).
class AlarmReliabilityScreen extends StatefulWidget {
  const AlarmReliabilityScreen({super.key, this.controller});

  /// Tests pass their own (with a fake notification backend). Normally created from the saved preferences.
  final AlarmTestController? controller;

  @override
  State<AlarmReliabilityScreen> createState() => _AlarmReliabilityScreenState();
}

class _AlarmReliabilityScreenState extends State<AlarmReliabilityScreen>
    with WidgetsBindingObserver {
  AlarmTestController? _test;
  Timer? _tick;
  DeviceInfo? _device;
  PhoneFamily? _picked; // the user chose another phone's steps
  bool? _fullScreen;
  ({bool? notifications, bool? exactAlarms}) _perm = (
    notifications: null,
    exactAlarms: null,
  );
  bool? _battery;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // they found the screen: the Today card is no longer needed (after this frame: it notifies listeners)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      appState.dismissAlarmNudge();
    });
    _init();
  }

  Future<void> _init() async {
    final c =
        widget.controller ??
        AlarmTestController(prefs: await SharedPreferences.getInstance());
    c.addListener(_changed);
    if (!mounted) {
      c.removeListener(_changed);
      return;
    }
    _test = c;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    unawaited(c.load());
    unawaited(_loadStatus());
    final d = await DevicePlatform.instance.deviceInfo();
    if (mounted) setState(() => _device = d);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  int _ticks = 0;
  void _onTick() {
    final c = _test;
    if (c == null || !mounted) return;
    if (c.phase == AlarmTestPhase.waiting) {
      setState(() {}); // the countdown
      if (++_ticks % 3 == 0 || c.secondsLeft == 0) unawaited(c.check());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _test?.removeListener(_changed);
    if (widget.controller == null) _test?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadStatus()); // back from a system settings page
      unawaited(
        _test?.check(),
      ); // the alarm may have rung while the app was away
    }
  }

  Future<void> _loadStatus() async {
    final p = await NotificationService.instance.permissionStatus();
    final b = await DevicePlatform.instance.batteryOptimizationIgnored();
    final fs = await DevicePlatform.instance.canUseFullScreenIntent();
    if (mounted) {
      setState(() {
        _perm = p;
        _battery = b;
        _fullScreen = fs;
      });
    }
  }

  // ------------------------------------------------------------------ actions
  Future<void> _allowNotifications() async {
    setState(() => _busy = true);
    await NotificationService.instance.requestPermissions();
    await _loadStatus();
    // still blocked (denied twice, or turned off in system settings) → the system page is the only way
    if (_perm.notifications == false) {
      await DevicePlatform.instance.openAppNotificationSettings();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _openOrAppSettings(Future<bool> Function() open) async {
    if (await open()) return;
    final ok = await DevicePlatform.instance.openAppSettings();
    if (!mounted) return;
    showToast(
      ok
          ? tr(
              'No direct link on this phone — opened the app settings instead.',
              'এই ফোনে সরাসরি লিংক নেই — তাই অ্যাপ সেটিংস খোলা হয়েছে।',
            )
          : tr(
              'Open your phone\'s Settings → Apps → Gochano Life.',
              'ফোনের সেটিংস → অ্যাপস → গোছানো লাইফ খুলুন।',
            ),
      error: !ok,
    );
  }

  Future<void> _startTest() async {
    final c = _test;
    if (c == null) return;
    final ok = await c.start();
    if (!mounted) return;
    if (!ok && c.unavailable) {
      showToast(
        tr(
          'Alarms aren\'t available on this device',
          'এই ডিভাইসে অ্যালার্ম চালু করা যায় না',
        ),
        error: true,
      );
    }
  }

  // ------------------------------------------------------------------ build
  PhoneFamily get _family =>
      _picked ??
      phoneFamilyOf(_device?.manufacturer ?? '', _device?.brand ?? '');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tr('Alarms & notifications', 'অ্যালার্ম ও নোটিফিকেশন'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FadeSlideIn(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: Text(
                  tr(
                    'Many phones stop apps in the background to save battery, and then alarms stay silent. Check these three things and test your alarm once.',
                    'অনেক ফোন ব্যাটারি বাঁচাতে ব্যাকগ্রাউন্ডের অ্যাপ বন্ধ করে দেয়, তখন অ্যালার্ম বাজে না। এই তিনটা জিনিস দেখে একবার অ্যালার্ম টেস্ট করে নিন।',
                  ),
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ),
            ),
            FadeSlideIn(index: 1, child: _statusCard(scheme)),
            const SizedBox(height: 14),
            FadeSlideIn(index: 2, child: _testCard(scheme)),
            const SizedBox(height: 14),
            FadeSlideIn(index: 3, child: _stepsCard(scheme)),
          ],
        ),
      ),
    );
  }

  Widget _card(ColorScheme scheme, {required Widget child, Key? key}) =>
      Container(
        key: key,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: child,
      );

  Widget _heading(String text, IconData icon, ColorScheme scheme) => Row(
    children: [
      Icon(icon, size: 20, color: scheme.primary),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ),
    ],
  );

  // ---- 1. live checks
  Widget _statusCard(ColorScheme scheme) {
    final rows = <Widget>[
      _checkRow(
        scheme,
        key: 'check-notifications',
        label: tr('Notifications', 'নোটিফিকেশন'),
        ok: _perm.notifications,
        fixLabel: tr('Allow', 'অনুমতি দিন'),
        onFix: _busy ? null : _allowNotifications,
      ),
      if (_perm.exactAlarms != null)
        _checkRow(
          scheme,
          key: 'check-exact',
          label: tr('Exact alarms', 'ঠিক সময়ে অ্যালার্ম'),
          ok: _perm.exactAlarms,
          fixLabel: tr('Allow', 'অনুমতি দিন'),
          onFix: () async {
            await DevicePlatform.instance.openExactAlarmSettings();
          },
        ),
      if (_fullScreen == false)
        _checkRow(
          scheme,
          key: 'check-fullscreen',
          label: tr('Full-screen alarm', 'ফুল-স্ক্রিন অ্যালার্ম'),
          ok: _fullScreen,
          fixLabel: tr('Allow', 'অনুমতি দিন'),
          onFix: () async {
            await NotificationService.instance.requestFullScreenPermission();
          },
        ),
      if (_battery != null)
        _checkRow(
          scheme,
          key: 'check-battery',
          label: tr('Battery limits', 'ব্যাটারি সেভার'),
          okText: tr('Not limited', 'বাধা নেই'),
          badText: tr('May be limited', 'বাধা দিতে পারে'),
          ok: _battery,
          fixLabel: tr('Fix', 'ঠিক করুন'),
          onFix: () =>
              _openOrAppSettings(DevicePlatform.instance.openBatterySettings),
        ),
    ];
    return _card(
      scheme,
      key: const ValueKey('status-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(
            tr('Checklist', 'চেকলিস্ট'),
            Icons.fact_check_rounded,
            scheme,
          ),
          const SizedBox(height: 12),
          ...rows,
          const SizedBox(height: 4),
          Text(
            tr(
              'Swiping the app away is fine. “Force stop” deletes all alarms until you open the app again.',
              'অ্যাপ সোয়াইপ করে বন্ধ করলে সমস্যা নেই। কিন্তু “Force stop” করলে অ্যাপ আবার না খোলা পর্যন্ত সব অ্যালার্ম মুছে যায়।',
            ),
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
          ),
          if (_perm.notifications == null &&
              _perm.exactAlarms == null &&
              _battery == null)
            Text(
              tr(
                'This phone manages these settings itself.',
                'এই ফোন এগুলো নিজেই ঠিক রাখে।',
              ),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }

  Widget _checkRow(
    ColorScheme scheme, {
    required String key,
    required String label,
    required bool? ok,
    required String fixLabel,
    required VoidCallback? onFix,
    String? okText,
    String? badText,
  }) {
    final (pillBg, pillFg) = AppColors.softPill(Theme.of(context).brightness);
    final bad = ok == false;
    final text = ok == null
        ? tr('Unknown', 'জানা যায়নি')
        : (ok
              ? (okText ?? tr('Allowed', 'অনুমতি আছে'))
              : (badText ?? tr('Not allowed', 'অনুমতি নেই')));
    return Padding(
      key: ValueKey(key),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(
            bad ? Icons.error_outline_rounded : Icons.check_circle_rounded,
            size: 22,
            color: bad
                ? AppColors.warn(Theme.of(context).brightness)
                : (ok == null
                      ? scheme.outline
                      : AppColors.done(Theme.of(context).brightness)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (bad)
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.warn(Theme.of(context).brightness),
                    ),
                  ),
              ],
            ),
          ),
          if (bad)
            FilledButton.tonal(
              key: ValueKey('$key-fix'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: onFix,
              child: Text(fixLabel),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: ok == true ? pillBg : scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ok == true ? pillFg : scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---- 2. test my alarm
  String _mmss(int seconds) =>
      n('${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}');

  Widget _testCard(ColorScheme scheme) {
    final c = _test;
    final phase = c?.phase ?? AlarmTestPhase.idle;
    final (pillBg, pillFg) = AppColors.softPill(Theme.of(context).brightness);
    final last = c?.last;

    Widget body;
    switch (phase) {
      case AlarmTestPhase.idle:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Gochano Life will ring a real alarm in about a minute. Lock your screen and put the phone down — just like on a normal day.',
                'গোছানো লাইফ প্রায় এক মিনিট পরে একটা আসল অ্যালার্ম বাজাবে। স্ক্রিন লক করে ফোনটা রেখে দিন — ঠিক যেমন সাধারণ দিনে থাকে।',
              ),
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('test-start'),
                onPressed: (c == null || c.busy) ? null : _startTest,
                icon: (c?.busy ?? false)
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.alarm_add_rounded, size: 20),
                label: Text(tr('Test my alarm', 'অ্যালার্ম টেস্ট করুন')),
              ),
            ),
          ],
        );
      case AlarmTestPhase.waiting:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    _mmss(c!.secondsLeft),
                    key: const ValueKey('test-countdown'),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: pillFg,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    c.secondsLeft == 0
                        ? tr('Checking…', 'দেখা হচ্ছে…')
                        : tr(
                            'Lock your screen now and wait for the alarm.',
                            'এখন স্ক্রিন লক করে অ্যালার্মের জন্য অপেক্ষা করুন।',
                          ),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                key: const ValueKey('test-cancel'),
                onPressed: c.cancel,
                child: Text(tr('Cancel', 'বাতিল')),
              ),
            ),
          ],
        );
      case AlarmTestPhase.needsAnswer:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Did the alarm ring?', 'অ্যালার্ম কি বেজেছিল?'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'We couldn\'t see it on this phone. If you heard it and dismissed it, choose Yes.',
                'আমরা এই ফোনে এটা দেখতে পাইনি। আপনি শুনে বন্ধ করে দিয়ে থাকলে “হ্যাঁ” বেছে নিন।',
              ),
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('test-yes'),
                    onPressed: () => _test!.answer(true),
                    child: Text(tr('Yes, it rang', 'হ্যাঁ, বেজেছিল')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('test-no'),
                    onPressed: () => _test!.answer(false),
                    child: Text(tr('No', 'না')),
                  ),
                ),
              ],
            ),
          ],
        );
    }

    return _card(
      scheme,
      key: const ValueKey('test-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(
            tr('Test my alarm', 'অ্যালার্ম টেস্ট করুন'),
            Icons.alarm_on_rounded,
            scheme,
          ),
          const SizedBox(height: 10),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: KeyedSubtree(key: ValueKey(phase), child: body),
            ),
          ),
          if (last != null) ...[
            const SizedBox(height: 14),
            _resultLine(scheme, last, key: 'test-last'),
            if (!last.ok)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  tr(
                    'Follow the steps for your phone below, then test again.',
                    'নিচে আপনার ফোনের ধাপগুলো মেনে আবার টেস্ট করুন।',
                  ),
                  key: const ValueKey('test-failed-hint'),
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ),
            if ((c?.history.length ?? 0) > 1) ...[
              const SizedBox(height: 8),
              for (final r in c!.history.skip(1))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _resultLine(scheme, r, dim: true),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _resultLine(
    ColorScheme scheme,
    AlarmTestResult r, {
    bool dim = false,
    String? key,
  }) {
    final color = r.ok
        ? AppColors.done(Theme.of(context).brightness)
        : AppColors.warn(Theme.of(context).brightness);
    return Row(
      key: key == null ? null : ValueKey(key),
      children: [
        Icon(
          r.ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
          size: dim ? 16 : 20,
          color: color,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.ok
                    ? tr('Alarm worked ✓', 'অ্যালার্ম ঠিকমতো বেজেছে ✓')
                    : tr('Alarm did not ring', 'অ্যালার্ম বাজেনি'),
                style: TextStyle(
                  fontWeight: dim ? FontWeight.w500 : FontWeight.w700,
                  color: dim ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
              Text(
                '${shortDate(r.at)} · ${timeLabel(r.at)}',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---- 3. steps for this phone
  static const _hasAutostart = {
    PhoneFamily.tecno,
    PhoneFamily.xiaomi,
    PhoneFamily.oppo,
    PhoneFamily.vivo,
    PhoneFamily.huawei,
  };

  String _familyName(PhoneFamily f) => alarmGuideFor(f).title;

  Widget _stepsCard(ColorScheme scheme) {
    final guide = alarmGuideFor(_family);
    final model = _device?.model ?? '';
    return _card(
      scheme,
      key: const ValueKey('steps-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(
            tr('Steps for your phone', 'আপনার ফোনের ধাপগুলো'),
            Icons.phone_android_rounded,
            scheme,
          ),
          const SizedBox(height: 4),
          Text(
            [
              guide.title,
              if (model.isNotEmpty && _picked == null) model,
            ].join(' · '),
            key: const ValueKey('steps-title'),
            style: TextStyle(
              color: scheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < guide.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      n(i + 1),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      guide.steps[i].text,
                      key: ValueKey('step-$i'),
                      style: const TextStyle(height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_hasAutostart.contains(_family))
                FilledButton.tonalIcon(
                  key: const ValueKey('open-autostart'),
                  onPressed: () => _openOrAppSettings(
                    DevicePlatform.instance.openAutostartSettings,
                  ),
                  icon: const Icon(Icons.rocket_launch_rounded, size: 18),
                  label: Text(tr('Open Autostart', 'Autostart খুলুন')),
                ),
              FilledButton.tonalIcon(
                key: const ValueKey('open-battery'),
                onPressed: () => _openOrAppSettings(
                  DevicePlatform.instance.openBatterySettings,
                ),
                icon: const Icon(Icons.battery_saver_rounded, size: 18),
                label: Text(tr('Battery settings', 'ব্যাটারি সেটিংস')),
              ),
              OutlinedButton.icon(
                key: const ValueKey('open-app-settings'),
                onPressed: () async {
                  await DevicePlatform.instance.openAppSettings();
                },
                icon: const Icon(Icons.settings_applications_rounded, size: 18),
                label: Text(tr('Open app settings', 'অ্যাপ সেটিংস খুলুন')),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            tr('Different phone? See its steps:', 'অন্য ফোন? তার ধাপ দেখুন:'),
            style: TextStyle(
              fontSize: 12.5,
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in PhoneFamily.values)
                ChoiceChip(
                  key: ValueKey('family-${f.name}'),
                  label: Text(
                    f == PhoneFamily.generic
                        ? tr('Other', 'অন্যান্য')
                        : _familyName(f),
                  ),
                  selected: _family == f,
                  onSelected: (_) => setState(() => _picked = f),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

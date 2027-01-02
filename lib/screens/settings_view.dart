import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../main.dart';
import '../models/models.dart';
import '../models/planning.dart';
import '../services/app_links.dart';
import '../services/device_platform.dart';
import '../services/links.dart';
import '../services/notification_service.dart';
import '../services/snooze.dart';
import '../theme.dart';
import '../utils/bangla_calendar.dart';
import '../utils/dates.dart' show timeLabel;
import '../utils/sign_in_method.dart';
import '../widgets/easy_time_picker.dart';
import '../widgets/app_dialog.dart';
import '../widgets/common.dart';
import '../services/analytics.dart';
import '../widgets/legal_links.dart';
import '../widgets/settings_widgets.dart';
import 'alarm_reliability_screen.dart';
import 'alarm_tone_screen.dart';
import '../services/alarm_sounds.dart';
import 'auth_sheet.dart';
import 'badges_screen.dart';
import 'onboarding.dart';
import 'prayer_times_screen.dart';
import 'verify_email_dialog.dart';
import 'task_form.dart';
import '../l10n/lang.dart';

class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView>
    with WidgetsBindingObserver {
  ({bool? notifications, bool? exactAlarms}) _perm = (
    notifications: null,
    exactAlarms: null,
  );
  bool _googleBusy = false,
      _signOutBusy = false,
      _exportBusy = false,
      _refreshBusy = false,
      _verifyBusy = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPerm();
    AppInfo.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadPerm(); // user may have changed it in system settings
    }
  }

  /// Android 14+: may we show full-screen alarms? null = not known / not Android.
  bool? _fullScreenAllowed;

  Future<void> _loadPerm() async {
    final p = await NotificationService.instance.permissionStatus();
    final fs = await DevicePlatform.instance.canUseFullScreenIntent();
    if (mounted) {
      setState(() {
        _perm = p;
        _fullScreenAllowed = fs;
      });
    }
  }

  String _fullScreenLabel(FullScreenMode m) => switch (m) {
    FullScreenMode.off => tr('Off', 'বন্ধ'),
    FullScreenMode.important => tr('Urgent tasks', 'জরুরি কাজে'),
    FullScreenMode.all => tr('All tasks', 'সব কাজে'),
  };

  Future<void> _pickFullScreen() async {
    final v = await showOptionSheet<FullScreenMode>(
      context,
      title: tr('Full-screen alarm', 'ফুল-স্ক্রিন অ্যালার্ম'),
      options: {for (final m in FullScreenMode.values) m: _fullScreenLabel(m)},
      selected: appState.fullScreenMode,
      footer: tr(
        'Like an alarm clock: the alarm fills the screen, even when the phone is locked, with Done and Snooze. “Urgent tasks” = tasks with high priority. The Sehri alarm is full-screen too unless this is off.',
        'অ্যালার্ম ঘড়ির মতো: ফোন লক থাকলেও পুরো স্ক্রিন জুড়ে অ্যালার্ম আসবে, সাথে “হয়ে গেছে” আর “স্নুজ”। “জরুরি কাজে” = যেসব কাজের গুরুত্ব বেশি। বন্ধ না করলে সেহরির অ্যালার্মও ফুল-স্ক্রিনে আসবে।',
      ),
    );
    if (v == null) return;
    HapticFeedback.selectionClick();
    await appState.setFullScreenMode(v);
    if (v != FullScreenMode.off && _fullScreenAllowed == false) {
      await NotificationService.instance.requestFullScreenPermission();
      await _loadPerm();
    }
  }

  // ------------------------------------------------------------------ actions
  Future<void> _resendVerification() async {
    if (_verifyBusy) return;
    final email = appState.user?.email ?? '';
    var seconds = appState.verificationCooldownLeft.inSeconds;
    if (appState.verificationCooldownLeft == Duration.zero) {
      setState(() => _verifyBusy = true);
      final r = await appState.sendVerificationCode();
      if (!mounted) return;
      setState(() => _verifyBusy = false);
      if (!r.ok) {
        showToast(r.error!, error: true);
        return;
      }
      if (!r.sent) {
        showToast(
          tr(
            'Your email is already confirmed',
            'আপনার ইমেইল আগেই ভেরিফাই করা হয়েছে',
          ),
        );
        return;
      }
      seconds = r.resendAfter;
    }
    final ok = await showVerifyEmailDialog(
      context,
      email: email,
      resendSeconds: seconds,
    );
    if (ok == true) {
      showToast(tr('Email confirmed', 'ইমেইল ভেরিফাই হয়েছে'));
    }
  }

  Future<void> _google() async {
    setState(() => _googleBusy = true);
    final o = await appState.signInWithGoogle();
    if (!mounted) return;
    setState(() => _googleBusy = false);
    if (o.needsSetup) {
      await showGoogleSetupDialog(context);
    } else if (o.error != null) {
      showToast(o.error!, error: true);
    } else if (o.ok) {
      showToast(
        o.merged > 0
            ? tr(
                'Signed in with Google · ${o.merged} task${o.merged == 1 ? '' : 's'} moved',
                'Google দিয়ে লগইন হয়েছে · ${n(o.merged)}টি কাজ যুক্ত হয়েছে',
              )
            : tr('Signed in with Google', 'Google দিয়ে লগইন হয়েছে'),
      );
    }
  }

  Future<void> _signOut() async {
    final yes = await showConfirmDialog(
      context,
      title: tr('Sign out?', 'লগআউট করবেন?'),
      message: tr(
        'Your tasks stay safe in your account. This phone goes back to an empty guest session until you sign in again.',
        'আপনার কাজগুলো অ্যাকাউন্টে নিরাপদে থাকবে। আবার লগইন না করা পর্যন্ত এই ফোনে নতুন করে গেস্ট হিসেবে শুরু হবে।',
      ),
      confirmLabel: tr('Sign out', 'লগআউট'),
      icon: Icons.logout_rounded,
    );
    if (yes != true || !mounted) return;
    setState(() => _signOutBusy = true);
    await appState.signOut();
    if (!mounted) return;
    setState(() => _signOutBusy = false);
    showToast(tr('Signed out', 'লগআউট হয়েছে'));
  }

  Future<void> _refresh() async {
    setState(() => _refreshBusy = true);
    await appState.refresh();
    if (!mounted) return;
    setState(() => _refreshBusy = false);
    if (appState.offline) {
      showToast(
        tr(
          "You're offline — showing saved data",
          'আপনি অফলাইনে — আগের সেভ করা তথ্য দেখাচ্ছে',
        ),
      );
      return;
    }
    showToast(
      appState.error == null
          ? tr('Up to date', 'সব আপডেট আছে')
          : appState.error!,
      error: appState.error != null,
    );
  }

  Future<void> _openAlarmReliability() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AlarmReliabilityScreen()),
    );
    if (mounted) _loadPerm();
  }

  /// Both halves of the default reminder (before and after the task's time) in one sheet.
  Future<void> _pickRemind() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => const DefaultReminderSheet(),
  );

  Future<void> _pickSnooze() async {
    final v = await showOptionSheet<int>(
      context,
      title: tr('Snooze: ring again in', 'স্নুজ করলে আবার বাজবে'),
      options: {
        for (final m in snoozeLengthOptions)
          m: tr('$m minutes', '${n(m)} মিনিট'),
      },
      selected: snoozeLengthOptions.contains(appState.snoozeMinutes)
          ? appState.snoozeMinutes
          : defaultSnoozeMinutes,
      footer: tr(
        'An alarm keeps ringing until you respond. “Snooze” stops it and rings again after this long. A “Snooze 1 hour” button is always there too.',
        'আপনি সাড়া না দেওয়া পর্যন্ত অ্যালার্ম বাজতে থাকে। “স্নুজ” চাপলে থামবে, আর এতক্ষণ পরে আবার বাজবে। “১ ঘণ্টা স্নুজ” বোতামটাও সবসময় থাকবে।',
      ),
    );
    if (v != null) {
      HapticFeedback.selectionClick();
      appState.setSnoozeMinutes(v);
    }
  }

  // ---------------------------------------------------------------- daily planning reminder
  Future<void> _setPlanning(PlanningSettings next) async {
    HapticFeedback.selectionClick();
    final err = await appState.setPlanning(next);
    if (!mounted || err == null) return;
    showToast(
      tr(
        'Saved on this phone — it will sync to your account when you’re back online',
        'এই ফোনে সেভ হয়েছে — নেট এলে অ্যাকাউন্টে সিঙ্ক হবে',
      ),
      error: true,
    );
  }

  Future<void> _pickPlanningTime() async {
    final p = appState.planning;
    final t = await showEasyTimePicker(
      context,
      initial: TimeOfDay(hour: p.hour, minute: p.minute),
      title: tr('When should I remind you?', 'কখন মনে করাব?'),
    );
    if (t == null || !mounted) return;
    await _setPlanning(p.copyWith(hour: t.hour, minute: t.minute));
  }

  Future<void> _pickPlanningWindow() async {
    final p = appState.planning;
    final v = await showOptionSheet<int>(
      context,
      title: tr('Planning window', 'প্ল্যান করার সময়'),
      options: {
        for (final m in planningWindowOptions)
          m: tr('$m minutes', '${n(m)} মিনিট'),
      },
      selected: planningWindowOptions.contains(p.windowMinutes)
          ? p.windowMinutes
          : PlanningSettings.defaults.windowMinutes,
      footer: tr(
        'How long the planning time stays open. If tomorrow is still empty at the end you get a “last call”.',
        'প্ল্যান করার সময় কতক্ষণ চলবে। শেষে আগামীকাল তখনো খালি থাকলে একটা “শেষ রিমাইন্ডার” পাবেন।',
      ),
    );
    if (v != null && mounted) await _setPlanning(p.copyWith(windowMinutes: v));
  }

  Widget _planningGroup(int index) {
    final b = Theme.of(context).brightness;
    final scheme = Theme.of(context).colorScheme;
    final p = appState.planning;
    return SettingsGroup(
      caption: tr('Planning', 'প্ল্যান'),
      index: index,
      children: [
        SettingsRow(
          key: const ValueKey('planning-toggle'),
          icon: Icons.edit_calendar_rounded,
          title: tr('Daily planning reminder', 'প্রতিদিনের প্ল্যান রিমাইন্ডার'),
          subtitle: p.enabled
              ? tr(
                  '${p.summary} · reminds you to add tomorrow’s tasks',
                  '${p.summary} · আগামীকালের কাজ যোগ করতে মনে করাবে',
                )
              : tr(
                  'A nudge each evening to add tomorrow’s tasks',
                  'প্রতি সন্ধ্যায় আগামীকালের কাজ যোগ করার কথা মনে করাবে',
                ),
          color: AppColors.tomorrow(b),
          showChevron: false,
          trailing: Switch(
            value: p.enabled,
            onChanged: (v) => _setPlanning(p.copyWith(enabled: v)),
          ),
          onTap: () => _setPlanning(p.copyWith(enabled: !p.enabled)),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !p.enabled
              ? const SizedBox(width: double.infinity)
              : Column(
                  key: const ValueKey('planning-details'),
                  children: [
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 62,
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                    SettingsRow(
                      key: const ValueKey('planning-time'),
                      icon: Icons.schedule_rounded,
                      title: tr('Start time', 'শুরুর সময়'),
                      color: AppColors.tomorrow(b),
                      value: timeLabel(DateTime(2000, 1, 1, p.hour, p.minute)),
                      onTap: _pickPlanningTime,
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 62,
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                    SettingsRow(
                      key: const ValueKey('planning-window'),
                      icon: Icons.timelapse_rounded,
                      title: tr('Window', 'কতক্ষণ'),
                      color: AppColors.tomorrow(b),
                      value: tr(
                        '${p.windowMinutes} min',
                        '${n(p.windowMinutes)} মিনিট',
                      ),
                      onTap: _pickPlanningWindow,
                    ),
                  ],
                ),
        ),
        SettingsRow(
          key: const ValueKey('weekly-report-toggle'),
          icon: Icons.insights_rounded,
          title: tr('Weekly report on Fridays', 'শুক্রবারে সাপ্তাহিক রিপোর্ট'),
          subtitle: tr(
            'Friday, 8 PM: your week in numbers, ready to share',
            'শুক্রবার রাত ৮টায়: আপনার সপ্তাহের হিসাব, শেয়ারের জন্য তৈরি',
          ),
          color: AppColors.warn(b),
          showChevron: false,
          trailing: Switch(
            value: appState.weeklyReportEnabled,
            onChanged: appState.setWeeklyReportEnabled,
          ),
          onTap: () =>
              appState.setWeeklyReportEnabled(!appState.weeklyReportEnabled),
        ),
      ],
    );
  }

  String _hijriAdjustLabel(int d) {
    final days = d == 0 ? '0' : (d > 0 ? '+$d' : '−${-d}');
    return isBn
        ? '${bnDigits(days)} দিন'
        : '$days day${d.abs() == 1 ? '' : 's'}';
  }

  Future<void> _pickHijriAdjust() async {
    final now = DateTime.now();
    final v = await showOptionSheet<int>(
      context,
      title: tr('Hijri date adjustment', 'হিজরি তারিখ মিলিয়ে নিন'),
      options: {
        for (var d = -2; d <= 2; d++)
          d: '${_hijriAdjustLabel(d)} · ${isBn ? toHijriDate(now, adjustDays: d).bangla : toHijriDate(now, adjustDays: d).latin}',
      },
      selected: appState.hijriAdjust,
      footer: tr(
        'Hijri dates are calculated (Umm al-Qura) and can differ by a day from your local moon sighting. Adjust to match your local calendar.',
        'হিজরি তারিখ হিসাব করে বের করা (উম্মুল কুরা), তাই স্থানীয় চাঁদ দেখার সাথে এক দিন এদিক-ওদিক হতে পারে। স্থানীয় ক্যালেন্ডারের সাথে মিলিয়ে নিন।',
      ),
    );
    if (v != null) {
      HapticFeedback.selectionClick();
      appState.setHijriAdjust(v);
    }
  }

  Future<void> _pickVoiceLanguage() async {
    final v = await showOptionSheet<String>(
      context,
      title: tr('Voice language', 'ভয়েসের ভাষা'),
      options: const {'bn': 'বাংলা (Bangla)', 'en': 'English'},
      selected: appState.voiceLanguage,
      footer: tr(
        'The language the microphone listens for when you add a task by voice. You can also switch it on the voice screen.',
        'বলে কাজ যোগ করার সময় মাইক্রোফোন এই ভাষা শুনবে। ভয়েস স্ক্রিন থেকেও বদলাতে পারবেন।',
      ),
    );
    if (v != null) {
      HapticFeedback.selectionClick();
      appState.setVoiceLanguage(v);
    }
  }

  Future<void> _export() async {
    setState(() => _exportBusy = true);
    final r = await appState.exportData();
    if (!mounted) return;
    if (r.error != null || r.data == null) {
      setState(() => _exportBusy = false);
      showToast(r.error ?? "Couldn't export your data", error: true);
      return;
    }
    final json = prettyJson(r.data);
    final shared = await shareExport(json, DateTime.now());
    if (!shared) {
      await Clipboard.setData(ClipboardData(text: json));
      showToast(
        "Couldn't open the share sheet — your data was copied to the clipboard",
      );
    }
    if (mounted) setState(() => _exportBusy = false);
  }

  Future<void> _delete() async {
    final guest = appState.isGuest;
    final done = await showAppDialog<bool>(
      context,
      barrierDismissible: false,
      builder: (_) => DeleteAccountDialog(isGuest: appState.isGuest),
    );
    if (done == true) {
      HapticFeedback.mediumImpact();
      showToast(
        guest
            ? tr('All your data was deleted', 'সব মুছে ফেলা হয়েছে')
            : tr('Account deleted', 'সব মুছে ফেলা হয়েছে'),
      );
      // the screen starts fresh: back to the top instead of resting at the bottom
      if (_scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    }
  }

  Future<void> _link(Future<bool> Function() opener) async {
    if (!await opener()) {
      showToast(
        tr(
          "Couldn't open that — please try again",
          'খোলা গেল না — আবার চেষ্টা করুন',
        ),
        error: true,
      );
    }
  }

  Future<void> _rate() async {
    final ok = await openStoreListing();
    if (ok || !mounted) return;
    await showInfoDialog(
      context,
      icon: Icons.star_rounded,
      title: tr(
        "Gochano Life isn't on the store yet",
        'গোছানো লাইফ এখনো স্টোরে আসেনি',
      ),
      message: tr(
        'Once it is published you will be able to rate it here. Thank you for the support!',
        'স্টোরে এলে এখান থেকেই রেটিং দিতে পারবেন। পাশে থাকার জন্য ধন্যবাদ!',
      ),
      buttonLabel: tr('OK', 'ঠিক আছে'),
    );
  }

  Future<void> _share() async {
    if (!await shareApp()) {
      showToast(
        tr("Couldn't open the share sheet", 'শেয়ার করার অপশন খোলা গেল না'),
        error: true,
      );
    }
  }

  // ------------------------------------------------------------------ hero
  Widget _heroButtons() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Google first: almost every Android phone in Bangladesh already has a Google account — one tap, no password.
        // Styled per Google's sign-in branding: white button, the four-colour G, dark text.
        FilledButton(
          key: const ValueKey('google-signin'),
          onPressed: _googleBusy ? null : _google,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            disabledBackgroundColor: Colors.white.withValues(alpha: 0.85),
            foregroundColor: const Color(0xFF1F1F1F),
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: _googleBusy
                ? const SizedBox(
                    key: ValueKey('b'),
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : Row(
                    key: const ValueKey('g'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GoogleLogo(size: 20),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          tr(
                            'Continue with Google',
                            'Google দিয়ে চালিয়ে যান',
                          ),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showAuthSheet(context, signUp: true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white60),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text(
                  tr('Create account', 'অ্যাকাউন্ট খুলুন'),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showAuthSheet(context, signUp: false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white60),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.login_rounded, size: 18),
                label: Text(
                  tr('Sign in', 'লগইন'),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LegalLinksText(
          prefix: tr(
            'By continuing you agree to our ',
            'চালিয়ে গেলে আপনি আমাদের ',
          ),
          style: TextStyle(
            fontSize: 11.5,
            color: Colors.white.withValues(alpha: 0.8),
            height: 1.35,
          ),
          linkColor: Colors.white,
        ),
      ],
    );
  }

  Widget _hero() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final u = appState.user;
    final guest = appState.isGuest;

    final Widget content;
    if (guest) {
      content = Column(
        key: const ValueKey('guest'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.person_outline_rounded,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr(
                    "You're using Gochano Life as a guest",
                    'আপনি গেস্ট হিসেবে গোছানো লাইফ ব্যবহার করছেন',
                  ),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr(
              'Your tasks are saved on this phone only. Create an account to sync them across all your devices.',
              'আপনার কাজগুলো শুধু এই ফোনে আছে। সব ডিভাইসে সিঙ্ক করতে একটি অ্যাকাউন্ট খুলুন।',
            ),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          _heroButtons(),
        ],
      );
    } else {
      final initial = (u?.name.trim().isNotEmpty ?? false)
          ? u!.name.trim()[0].toUpperCase()
          : '?';
      content = Row(
        key: const ValueKey('account'),
        children: [
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: _Avatar(initial: initial, picture: u?.picture),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  u?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  u?.email ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.88)),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _HeroPill(
                      key: ValueKey('pill-synced'),
                      leading: StatusDot(color: AppColors.aqua),
                      label: tr('Synced', 'সিঙ্ক হয়েছে'),
                    ),
                    ..._methodPill(u),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    return FadeSlideIn(
      child: Container(
        margin: const EdgeInsets.only(bottom: 22),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: AppColors.heroGradient,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: AppColors.navy.withValues(alpha: dark ? 0.5 : 0.28),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: content,
          ),
        ),
      ),
    );
  }

  /// The "how you signed in" pill (see [signInPillFor]).
  List<Widget> _methodPill(SessionUser? u) {
    final kind = signInPillFor(
      method: appState.signInMethod,
      provider: u?.provider ?? 'password',
      hasGoogle: u?.hasGoogle ?? false,
    );
    return [
      switch (kind) {
        SignInPill.google => _HeroPill(
          key: ValueKey('pill-google'),
          leading: _GoogleG(),
          label: tr('Signed in with Google', 'Google দিয়ে লগইন'),
        ),
        SignInPill.both => _HeroPill(
          key: ValueKey('pill-both'),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.mail_outline_rounded, size: 14, color: Colors.white),
              SizedBox(width: 3),
              _GoogleG(),
            ],
          ),
          label: tr('Email + Google', 'ইমেইল + Google'),
        ),
        SignInPill.email => _HeroPill(
          key: ValueKey('pill-email'),
          leading: Icon(
            Icons.mail_outline_rounded,
            size: 14,
            color: Colors.white,
          ),
          label: tr('Signed in with email', 'ইমেইল দিয়ে লগইন'),
        ),
      },
    ];
  }

  // ------------------------------------------------------------------ groups
  Widget _accountGroup() {
    final u = appState.user;
    final google = u?.isGoogle ?? false;
    final note = u == null
        ? null
        : accountNoteFor(provider: u.provider, hasGoogle: u.hasGoogle);
    return SettingsGroup(
      caption: tr('Account', 'অ্যাকাউন্ট'),
      index: 1,
      children: [
        if (u != null && u.needsEmailVerification) _verifyRow(),
        SettingsRow(
          icon: Icons.edit_outlined,
          title: tr('Change name', 'নাম বদলান'),
          value: appState.user?.name,
          onTap: () async {
            final ok = await showAppDialog<bool>(
              context,
              builder: (_) => const _NameDialog(),
            );
            if (ok == true) showToast(tr('Name updated', 'নাম বদলানো হয়েছে'));
          },
        ),
        if (note != null)
          Padding(
            key: ValueKey(
              note == AccountNote.googleOnly ? 'google-info' : 'both-info',
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    accountNoteText(note),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        // A Google-only account has no password of its own, so there is nothing to change.
        if (!google)
          SettingsRow(
            icon: Icons.key_rounded,
            title: tr('Change password', 'পাসওয়ার্ড বদলান'),
            onTap: () async {
              final ok = await showAppDialog<bool>(
                context,
                builder: (_) => const _PasswordDialog(),
              );
              if (ok == true) {
                showToast(tr('Password changed', 'পাসওয়ার্ড বদলানো হয়েছে'));
              }
            },
          ),
        SettingsRow(
          icon: Icons.logout_rounded,
          title: tr('Sign out', 'লগআউট'),
          destructive: true,
          busy: _signOutBusy,
          showChevron: false,
          onTap: _signOut,
        ),
      ],
    );
  }

  /// "Email not confirmed" — tap to get a 6-digit code and enter it.
  Widget _verifyRow() {
    return SettingsRow(
      key: const ValueKey('verify-email-row'),
      icon: Icons.mark_email_unread_outlined,
      color: AppColors.warn(Theme.of(context).brightness),
      title: tr('Email not confirmed', 'ইমেইল ভেরিফাই করা হয়নি'),
      subtitle: tr(
        'Tap to get a 6-digit code by email',
        'ইমেইলে ৬ সংখ্যার কোড পেতে চাপুন',
      ),
      trailing: Text(
        tr('Verify', 'ভেরিফাই'),
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
          fontSize: 13.5,
        ),
      ),
      showChevron: false,
      busy: _verifyBusy,
      onTap: _resendVerification,
    );
  }

  Widget _notificationsRow() {
    final scheme = Theme.of(context).colorScheme;
    final nt = _perm.notifications, e = _perm.exactAlarms;
    final bad = nt == false || e == false;
    final unknown = nt == null && e == null;
    final color = unknown
        ? scheme.outline
        : (bad ? scheme.error : AppColors.done(Theme.of(context).brightness));
    final text = unknown
        ? tr('Managed by the system', 'ফোন নিজেই ঠিক রাখে')
        : (bad
              ? tr(
                  'Needs permission — tap to fix',
                  'অনুমতি দরকার — চেপে ঠিক করুন',
                )
              : tr('All set — test it', 'সব ঠিক আছে — টেস্ট করে দেখুন'));
    return SettingsRow(
      icon: Icons.notifications_active_outlined,
      key: const ValueKey('alarm-reliability-row'),
      title: tr('Alarms & notifications', 'অ্যালার্ম ও নোটিফিকেশন'),
      color: AppColors.tomorrow(Theme.of(context).brightness),
      onTap: _openAlarmReliability,
      subtitleWidget: Row(
        children: [
          StatusDot(color: color),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Three short groups instead of one long list: general, alarms, prayer & calendar.
  Widget _preferencesGroup(int index) {
    final b = Theme.of(context).brightness;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          caption: tr('Preferences', 'সাধারণ'),
          index: index,
          children: [
            SettingsControlRow(
              key: const ValueKey('language-row'),
              icon: Icons.translate_rounded,
              title: 'Language / ভাষা',
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<AppLang>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: AppLang.bn,
                      label: Text('বাংলা', key: ValueKey('lang-bn')),
                    ),
                    ButtonSegment(
                      value: AppLang.en,
                      label: Text('English', key: ValueKey('lang-en')),
                    ),
                  ],
                  selected: {appLang.value},
                  onSelectionChanged: (s) {
                    HapticFeedback.selectionClick();
                    appState.setUiLanguage(s.first);
                  },
                ),
              ),
            ),
            SettingsControlRow(
              icon: Icons.palette_outlined,
              title: tr('Appearance', 'থিম'),
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: appState.themeMode,
                builder: (context, mode, _) => SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: Icon(Icons.brightness_auto_rounded, size: 18),
                        label: Text(tr('System', 'ফোনের মতো')),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(Icons.light_mode_rounded, size: 18),
                        label: Text(tr('Light', 'লাইট')),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(Icons.dark_mode_rounded, size: 18),
                        label: Text(tr('Dark', 'ডার্ক')),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (s) {
                      HapticFeedback.selectionClick();
                      appState.setThemeMode(s.first);
                    },
                  ),
                ),
              ),
            ),
            SettingsRow(
              icon: Icons.mic_rounded,
              title: tr('Voice language', 'ভয়েসের ভাষা'),
              color: AppColors.today(b),
              value: appState.voiceLanguage == 'bn' ? 'বাংলা' : 'English',
              onTap: _pickVoiceLanguage,
            ),
          ],
        ),
        SettingsGroup(
          caption: tr('Alarms & reminders', 'অ্যালার্ম ও রিমাইন্ডার'),
          index: index,
          children: [
            _notificationsRow(),
            SettingsRow(
              key: const ValueKey('default-remind-row'),
              icon: Icons.alarm_rounded,
              title: tr('Default reminder', 'ডিফল্ট রিমাইন্ডার'),
              subtitle: defaultReminderSummary(
                appState.defaultRemind,
                appState.defaultRemindAfter,
              ),
              color: AppColors.today(b),
              onTap: _pickRemind,
            ),
            SettingsRow(
              icon: Icons.snooze_rounded,
              title: tr('Snooze', 'স্নুজ'),
              color: AppColors.tomorrow(b),
              value: tr(
                'again in ${appState.snoozeMinutes} min',
                '${n(appState.snoozeMinutes)} মিনিট পরে',
              ),
              onTap: _pickSnooze,
            ),
            if (AlarmSounds.instance.supported)
              SettingsRow(
                key: const ValueKey('alarm-tone-row'),
                icon: Icons.music_note_rounded,
                title: tr('Alarm tone', 'অ্যালার্ম টোন'),
                subtitle: alarmToneLabel(),
                color: AppColors.today(b),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AlarmToneScreen(),
                    ),
                  );
                  if (mounted) setState(() {});
                },
              ),
            SettingsRow(
              key: const ValueKey('vibrate-row'),
              icon: Icons.vibration_rounded,
              title: tr('Vibration', 'ভাইব্রেশন'),
              subtitle: tr(
                'The phone shakes with every alarm',
                'সব অ্যালার্মের সাথে ফোন কাঁপবে',
              ),
              color: AppColors.tomorrow(b),
              showChevron: false,
              trailing: Switch(
                key: const ValueKey('vibrate-switch'),
                value: alarmSound.vibrate,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  appState.setAlarmVibrate(v);
                },
              ),
              onTap: () {
                HapticFeedback.selectionClick();
                appState.setAlarmVibrate(!alarmSound.vibrate);
              },
            ),
            SettingsRow(
              key: const ValueKey('fullscreen-row'),
              icon: Icons.fullscreen_rounded,
              title: tr('Full-screen alarm', 'ফুল-স্ক্রিন অ্যালার্ম'),
              subtitle:
                  appState.fullScreenMode != FullScreenMode.off &&
                      _fullScreenAllowed == false
                  ? tr(
                      'Needs permission — tap, then allow',
                      'অনুমতি দরকার — চেপে অনুমতি দিন',
                    )
                  : tr(
                      'Fills the screen, even when locked',
                      'ফোন লক থাকলেও পুরো পর্দা জুড়ে',
                    ),
              color: AppColors.warn(b),
              value: _fullScreenLabel(appState.fullScreenMode),
              // picking (even the same choice again) asks for the permission when it is missing
              onTap: _pickFullScreen,
            ),
          ],
        ),
        SettingsGroup(
          caption: tr('Prayer & calendar', 'নামাজ ও ক্যালেন্ডার'),
          index: index,
          children: [
            SettingsRow(
              key: const ValueKey('prayer-row'),
              icon: Icons.mosque_rounded,
              title: tr('Prayer & Ramadan', 'নামাজ ও রমজান'),
              subtitle: tr(
                'District, prayer alarms, Sehri & Iftar',
                'জেলা, ওয়াক্তের অ্যালার্ম, সেহরি-ইফতার',
              ),
              color: AppColors.today(b),
              value: isBn
                  ? appState.ramadanDistrict.bn
                  : appState.ramadanDistrict.en,
              onTap: () => openPrayerTimes(context),
            ),
            // the same switch as on the Prayer times page (both read appState, so they stay in sync)
            SettingsRow(
              key: const ValueKey('settings-prayer-toggle'),
              icon: Icons.alarm_on_rounded,
              title: tr(
                'Reminders by prayer time',
                'নামাজের সময় ধরে রিমাইন্ডার',
              ),
              subtitle: tr(
                'Set tasks like “after Asr”; the time follows the prayer',
                '“আসরের পরে” এভাবে কাজ রাখুন, সময় নামাজের সাথে মিলবে',
              ),
              color: AppColors.today(b),
              showChevron: false,
              trailing: Switch(
                key: const ValueKey('settings-prayer-switch'),
                value: appState.prayerTimesEnabled,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  appState.setPrayerTimesEnabled(v);
                },
              ),
              onTap: () {
                HapticFeedback.selectionClick();
                appState.setPrayerTimesEnabled(!appState.prayerTimesEnabled);
              },
            ),
            SettingsRow(
              key: const ValueKey('calendar-row'),
              icon: Icons.calendar_month_rounded,
              title: tr('Hijri date', 'হিজরি তারিখ'),
              subtitle: tr(
                'Today ${toHijriDate(DateTime.now(), adjustDays: appState.hijriAdjust).latin}. Change it if your moon sighting differs',
                'আজ ${toHijriDate(DateTime.now(), adjustDays: appState.hijriAdjust).bangla}। চাঁদ দেখার সাথে না মিললে বদলান',
              ),
              color: AppColors.tomorrow(b),
              value: _hijriAdjustLabel(appState.hijriAdjust),
              onTap: _pickHijriAdjust,
            ),
          ],
        ),
      ],
    );
  }

  Widget _privacyGroup(int index) => SettingsGroup(
    caption: tr('Data & privacy', 'ডাটা ও গোপনীয়তা'),
    index: index,
    children: [
      ValueListenableBuilder<bool>(
        valueListenable: Analytics.instance.enabled,
        builder: (context, on, _) => SettingsRow(
          key: const ValueKey('analytics-row'),
          icon: Icons.insights_rounded,
          // short here: the long onboarding wording was cut off in a settings row
          title: tr('Share usage stats', 'ব্যবহারের হিসাব পাঠান'),
          subtitle: tr(
            'Anonymous counts only — never your tasks or email',
            'শুধু নামহীন সংখ্যা — কাজ বা ইমেইল কখনো না',
          ),
          showChevron: false,
          trailing: Switch(
            key: const ValueKey('analytics-switch'),
            value: on,
            onChanged: (v) => Analytics.instance.setOptIn(v),
          ),
          onTap: () => Analytics.instance.setOptIn(!on),
        ),
      ),
      SettingsRow(
        icon: Icons.ios_share_rounded,
        title: tr('Export my data', 'আমার ডাটা ডাউনলোড'),
        subtitle: tr(
          'A JSON copy of your tasks, goals, expenses and ledger',
          'আপনার কাজ, লক্ষ্য, হিসাব ও ধার-দেনার একটি JSON কপি',
        ),
        busy: _exportBusy,
        onTap: _export,
      ),
      SettingsRow(
        icon: Icons.privacy_tip_outlined,
        title: tr('Privacy Policy', 'গোপনীয়তা নীতি'),
        onTap: () => _link(openPrivacy),
      ),
      SettingsRow(
        icon: Icons.description_outlined,
        title: tr('Terms of Service', 'ব্যবহারের শর্তাবলি'),
        onTap: () => _link(openTerms),
      ),
      SettingsRow(
        icon: Icons.delete_forever_rounded,
        title: appState.isGuest
            ? tr('Delete all my data', 'আমার সব ডাটা মুছুন')
            : tr('Delete account', 'অ্যাকাউন্ট মুছুন'),
        subtitle: tr(
          'Permanent — this cannot be undone',
          'একবার মুছলে আর ফেরত আনা যাবে না',
        ),
        destructive: true,
        onTap: _delete,
      ),
    ],
  );

  Widget _helpGroup(int index) {
    final b = Theme.of(context).brightness;
    return SettingsGroup(
      caption: tr('Help & feedback', 'সাহায্য ও মতামত'),
      index: index,
      children: [
        SettingsRow(
          key: const ValueKey('tour-row'),
          icon: Icons.waving_hand_outlined,
          title: tr('Show the welcome tour again', 'শুরুর গাইড আবার দেখুন'),
          subtitle: tr(
            'Language, name, alerts and your first task, step by step',
            'ভাষা, নাম, অ্যালার্ট আর প্রথম কাজ, ধাপে ধাপে',
          ),
          color: AppColors.tomorrow(b),
          onTap: () => showOnboarding(context),
        ),
        SettingsRow(
          key: const ValueKey('support-row'),
          icon: Icons.mail_outline_rounded,
          title: tr('Support & feedback', 'সাপোর্ট ও মতামত'),
          subtitle: tr(
            'Email us about a problem or an idea',
            'সমস্যা বা পরামর্শ ইমেইলে জানান',
          ),
          color: AppColors.today(b),
          onTap: () =>
              _link(() => composeSupportMail(subject: 'Gochano Life support')),
        ),
        SettingsRow(
          icon: Icons.star_outline_rounded,
          title: tr('Rate Gochano Life', 'গোছানো লাইফ-কে রেটিং দিন'),
          color: AppColors.warn(Theme.of(context).brightness),
          onTap: _rate,
        ),
        SettingsRow(
          icon: Icons.share_outlined,
          title: tr('Share Gochano Life', 'গোছানো লাইফ শেয়ার করুন'),
          color: AppColors.today(b),
          onTap: _share,
        ),
      ],
    );
  }

  Widget _aboutGroup(int index) => SettingsGroup(
    caption: tr('About', 'অ্যাপ সম্পর্কে'),
    index: index,
    children: [
      SettingsRow(
        icon: Icons.info_outline_rounded,
        title: tr('Version', 'ভার্সন'),
        value: nums('${AppInfo.version} (${AppInfo.build})'),
        showChevron: false,
      ),
      SettingsRow(
        icon: Icons.code_rounded,
        title: tr('Open-source licenses', 'ওপেন-সোর্স লাইসেন্স'),
        onTap: () => showLicensePage(
          context: context,
          applicationName: appName,
          applicationVersion: AppInfo.version,
        ),
      ),
      SettingsRow(
        icon: Icons.refresh_rounded,
        title: tr('Refresh data', 'ডাটা রিফ্রেশ'),
        subtitle: appState.pendingChanges > 0
            ? tr(
                '${appState.pendingChanges} change${appState.pendingChanges == 1 ? '' : 's'} waiting to sync',
                '${n(appState.pendingChanges)}টি পরিবর্তন সিঙ্কের অপেক্ষায়',
              )
            : (appState.offline
                  ? tr(
                      'Offline — showing saved data',
                      'অফলাইন — আগের সেভ করা তথ্য দেখাচ্ছে',
                    )
                  : null),
        busy: _refreshBusy,
        showChevron: false,
        onTap: _refresh,
      ),
      if (kDebugMode)
        SettingsRow(
          icon: Icons.dns_outlined,
          title: tr('Server', 'সার্ভার'),
          subtitle: apiUrl,
          showChevron: false,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The tab body is a const widget, so it must listen itself or it would never see sign-in/out.
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final guest = appState.isGuest;
        var i = 1;
        return ListView(
          key: const ValueKey('settings-list'),
          controller: _scroll,
          primary: false,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
          children: [
            _hero(),
            const Padding(
              padding: EdgeInsets.only(bottom: 22),
              child: BadgesStrip(),
            ),
            if (!guest) _accountGroup(),
            _preferencesGroup(guest ? i++ : 2),
            _planningGroup(guest ? i++ : 3),
            _privacyGroup(guest ? i++ : 4),
            _helpGroup(guest ? i++ : 5),
            _aboutGroup(guest ? i++ : 6),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Center(
                child: Text(
                  AppInfo.label,
                  style: TextStyle(fontSize: 12, color: scheme.outline),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------- sheets & dialogs (own their controllers)

/// The default reminder as one line: "At the task time" or "10 min before · 5 min after".
String defaultReminderSummary(int before, int after) {
  if (before == 0 && after == 0) return tr('At the task time', 'কাজের সময়েই');
  return [
    if (before > 0) remindOptions[before] ?? '',
    tr('at the time', 'সময়মতো'),
    if (after > 0) remindAfterOptions[after] ?? '',
  ].join(' · ');
}

/// Settings → Default reminder: an optional reminder before the task and one after it (if still not done).
/// Each tap is saved at once; the line at the bottom shows what a 7 PM task would do.
class DefaultReminderSheet extends StatelessWidget {
  const DefaultReminderSheet({super.key});

  static String _chip(int m) => switch (m) {
    0 => tr('Off', 'বন্ধ'),
    60 => tr('1 hour', '১ ঘণ্টা'),
    1440 => tr('1 day', '১ দিন'),
    _ => tr('$m min', '${n(m)} মিনিট'),
  };

  Widget _group(
    BuildContext context,
    String key,
    String label,
    Iterable<int> options,
    int selected,
    ValueChanged<int> onPick,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final m in options)
            ChoiceChip(
              key: ValueKey('$key-$m'),
              label: Text(_chip(m)),
              selected: selected == m,
              onSelected: (_) {
                HapticFeedback.selectionClick();
                onPick(m);
              },
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: ListenableBuilder(
          listenable: appState,
          builder: (context, _) {
            final before = appState.defaultRemind;
            final after = appState.defaultRemindAfter;
            final now = DateTime.now();
            final example = DateTime(now.year, now.month, now.day, 19);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Default reminder', 'ডিফল্ট রিমাইন্ডার'),
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(
                    'The alarm always rings at the task time. Add one before, after, or both. You can change it for any task.',
                    'কাজের সময়ে অ্যালার্ম সবসময়ই বাজবে। চাইলে আগে, পরে বা দুটোই যোগ করুন। প্রতিটা কাজে আলাদা করে বদলানো যায়।',
                  ),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                _group(
                  context,
                  'before',
                  tr('Before the task', 'কাজের আগে'),
                  remindOptions.keys,
                  before,
                  appState.setDefaultRemind,
                ),
                _group(
                  context,
                  'after',
                  tr(
                    'After the task (only if not done)',
                    'কাজের পরে (শেষ না হলে)',
                  ),
                  remindAfterOptions.keys,
                  after,
                  appState.setDefaultRemindAfter,
                ),
                const SizedBox(height: 14),
                Text(
                  tr(
                    'For a 7 PM task: ${remindPreview(example, before, after)}',
                    'সন্ধ্যা ৭টার কাজ হলে: ${remindPreview(example, before, after)}',
                  ),
                  key: const ValueKey('default-remind-preview'),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('default-remind-ok'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(tr('OK', 'ঠিক আছে')),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Permanent deletion. The red button stays disabled until the user types DELETE (or মুছুন in Bangla).
class DeleteAccountDialog extends StatelessWidget {
  const DeleteAccountDialog({super.key, required this.isGuest});
  final bool isGuest;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppFormDialog<TextEditingController>(
      icon: Icons.warning_amber_rounded,
      tone: AppDialogTone.danger,
      title: isGuest
          ? tr('Delete all my data?', 'আমার সব ডাটা মুছবেন?')
          : tr('Delete your account?', 'অ্যাকাউন্ট মুছবেন?'),
      message: isGuest
          ? tr(
              'This permanently deletes all your tasks, goals, expenses and ledger entries stored on our server for this phone. It cannot be undone.',
              'এই ফোনের জন্য আমাদের সার্ভারে রাখা আপনার সব কাজ, লক্ষ্য, হিসাব ও ধার-দেনা স্থায়ীভাবে মুছে যাবে। পরে আর ফেরত আনা যাবে না।',
            )
          : tr(
              'This permanently deletes your account, all your tasks, goals, expenses and ledger entries. Because your account is synced, they will be removed from all your devices too. It cannot be undone.',
              'আপনার অ্যাকাউন্ট, সব কাজ, লক্ষ্য, হিসাব ও ধার-দেনা স্থায়ীভাবে মুছে যাবে। অ্যাকাউন্ট সিঙ্ক করা থাকায় সব ডিভাইস থেকেও মুছে যাবে। পরে আর ফেরত আনা যাবে না।',
            ),
      confirmLabel: isGuest
          ? tr('Delete everything', 'সব মুছে ফেলুন')
          : tr('Delete account', 'অ্যাকাউন্ট মুছুন'),
      create: TextEditingController.new,
      dispose: (c) => c.dispose(),
      canSubmit: (c) => deleteConfirmed(c.text),
      builder: (context, c, scope) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            tr('Type DELETE to confirm', 'নিশ্চিত করতে “মুছুন” লিখুন'),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: c,
            enabled: !scope.busy,
            autocorrect: false,
            textCapitalization: isBn
                ? TextCapitalization.none
                : TextCapitalization.characters,
            onChanged: (_) => scope.rebuild(),
            onSubmitted: (_) => scope.submit(),
            decoration: fieldDecoration(context, tr('DELETE', 'মুছুন')),
          ),
        ],
      ),
      onSubmit: (_) async {
        final e = await appState.deleteAccount();
        if (e != null) showToast(e, error: true);
        return e;
      },
    );
  }
}

// ---------------------------------------------------------------------- dialogs (own their controllers)

/// Profile picture from the server (Google accounts) with a graceful fallback to the initial.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.initial, this.picture});
  final String initial;
  final String? picture;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 60,
      height: 60,
      alignment: Alignment.center,
      color: AppColors.aquaSoft,
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          color: AppColors.navy,
        ),
      ),
    );
    final url = picture;
    return ClipOval(
      child: SizedBox(
        width: 60,
        height: 60,
        child: (url == null || url.isEmpty)
            ? fallback
            : Image.network(
                url,
                key: const ValueKey('avatar-image'),
                width: 60,
                height: 60,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : fallback,
              ),
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({super.key, required this.leading, required this.label});
  final Widget leading;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        leading,
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

/// A small white badge with Google's four-colour G (for the "signed in with Google" pill).
class _GoogleG extends StatelessWidget {
  const _GoogleG();

  @override
  Widget build(BuildContext context) => Container(
    width: 16,
    height: 16,
    padding: const EdgeInsets.all(2),
    decoration: const BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
    ),
    child: const GoogleLogo(size: 12),
  );
}

/// Google's "G" mark, drawn (no image asset, no package): blue, green, yellow and red arcs plus the blue bar.
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({super.key, this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Google',
    child: CustomPaint(size: Size.square(size), painter: _GoogleLogoPainter()),
  );
}

class _GoogleLogoPainter extends CustomPainter {
  static const _gGreen = 0xFF34A853; // google-brand

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.22;
    final r = (size.width - w) / 2;
    final c = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: c, radius: r);
    double deg(double d) => d * 3.141592653589793 / 180;
    Paint p(int color) => Paint()
      ..color = Color(color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    // the G opens to the right, above the bar: blue only runs from the bar downwards
    canvas.drawArc(rect, 0, deg(45), false, p(0xFF4285F4)); // blue, right
    canvas.drawArc(rect, deg(45), deg(90), false, p(_gGreen)); // green, bottom
    canvas.drawArc(
      rect,
      deg(135),
      deg(80),
      false,
      p(0xFFFBBC05),
    ); // yellow, left
    canvas.drawArc(rect, deg(215), deg(100), false, p(0xFFEA4335)); // red, top
    canvas.drawRect(
      Rect.fromLTRB(c.dx, c.dy - w / 2, c.dx + r + w / 2, c.dy + w / 2),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// tr("Google sign-in needs setup", 'Google লগইন সেটআপ করতে হবে'): an info dialog with the Firebase steps as a numbered list.
Future<void> showGoogleSetupDialog(BuildContext context) {
  final muted = Theme.of(context).colorScheme.onSurfaceVariant;
  return showInfoDialog(
    context,
    icon: Icons.settings_suggest_rounded,
    title: tr('Google sign-in needs setup', 'Google লগইন সেটআপ করতে হবে'),
    buttonLabel: tr('Got it', 'বুঝেছি'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppDialogStep(
          number: 1,
          text: 'Firebase console → Authentication → Get started → Sign-in method → enable Google.',
        ),
        const AppDialogStep(
          number: 2,
          text:
              "Project settings → Your apps → add an Android app with this app's package name and your SHA-1 / SHA-256 "
              '(debug key: cd android && ./gradlew signingReport). Add an iOS app too if you build for iOS.',
        ),
        const AppDialogStep(
          number: 3,
          text:
              'Copy apiKey, appId and messagingSenderId from the generated google-services.json and run the app with '
              '--dart-define=FIREBASE_API_KEY=… --dart-define=FIREBASE_ANDROID_APP_ID=… --dart-define=FIREBASE_MESSAGING_SENDER_ID=…',
        ),
        Text(
          tr(
            'Email and password sign-in works without any of this.',
            'ইমেইল ও পাসওয়ার্ড দিয়ে লগইন এগুলো ছাড়াই কাজ করে।',
          ),
          style: TextStyle(color: muted, fontSize: 13),
        ),
      ],
    ),
  );
}

class _NameDialog extends StatelessWidget {
  const _NameDialog();

  @override
  Widget build(BuildContext context) {
    return AppFormDialog<TextEditingController>(
      icon: Icons.edit_rounded,
      title: tr('Change name', 'নাম বদলান'),
      message: tr(
        'This is how your name appears in the app.',
        'অ্যাপে আপনার নাম এভাবে দেখাবে।',
      ),
      confirmLabel: tr('Save', 'সেভ করুন'),
      create: () => TextEditingController(text: appState.user?.name),
      dispose: (c) => c.dispose(),
      validate: (c) =>
          c.text.trim().isEmpty ? tr('Enter a name', 'একটি নাম লিখুন') : null,
      builder: (context, c, scope) => TextField(
        controller: c,
        autofocus: true,
        enabled: !scope.busy,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onChanged: (_) => scope.rebuild(),
        onSubmitted: (_) => scope.submit(),
        decoration: fieldDecoration(
          context,
          tr('Name', 'নাম'),
          icon: Icons.person_outline_rounded,
        ),
      ),
      onSubmit: (c) => appState.updateName(c.text.trim()),
    );
  }
}

class _PasswordDialog extends StatelessWidget {
  const _PasswordDialog();

  @override
  Widget build(BuildContext context) {
    return AppFormDialog<
      ({TextEditingController old, TextEditingController next})
    >(
      icon: Icons.key_rounded,
      title: tr('Change password', 'পাসওয়ার্ড বদলান'),
      message: tr(
        'Use at least 6 characters.',
        'কমপক্ষে ৬ অক্ষর ব্যবহার করুন।',
      ),
      confirmLabel: tr('Change', 'বদলান'),
      create: () =>
          (old: TextEditingController(), next: TextEditingController()),
      dispose: (f) {
        f.old.dispose();
        f.next.dispose();
      },
      validate: (f) => (f.old.text.isEmpty || f.next.text.length < 6)
          ? tr(
              'Enter your current password and a new one (6+ characters)',
              'এখনকার পাসওয়ার্ড ও নতুন পাসওয়ার্ড (৬+ অক্ষর) লিখুন',
            )
          : null,
      builder: (context, f, scope) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: f.old,
            obscureText: true,
            enabled: !scope.busy,
            onChanged: (_) => scope.rebuild(),
            decoration: fieldDecoration(
              context,
              tr('Current password', 'এখনকার পাসওয়ার্ড'),
              icon: Icons.lock_outline_rounded,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: f.next,
            obscureText: true,
            enabled: !scope.busy,
            textInputAction: TextInputAction.done,
            onChanged: (_) => scope.rebuild(),
            onSubmitted: (_) => scope.submit(),
            decoration: fieldDecoration(
              context,
              tr('New password', 'নতুন পাসওয়ার্ড'),
              icon: Icons.lock_rounded,
            ),
          ),
        ],
      ),
      onSubmit: (f) => appState.changePassword(f.old.text, f.next.text),
    );
  }
}

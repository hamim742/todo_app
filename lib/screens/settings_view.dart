import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../main.dart';
import '../models/models.dart';
import '../models/planning.dart';
import '../services/app_links.dart';
import '../services/links.dart';
import '../services/notification_service.dart';
import '../services/snooze.dart';
import '../theme.dart';
import '../utils/dates.dart' show timeLabel;
import '../utils/sign_in_method.dart';
import '../widgets/app_dialog.dart';
import '../widgets/common.dart';
import '../widgets/legal_links.dart';
import '../widgets/settings_widgets.dart';
import 'auth_sheet.dart';
import 'task_form.dart' show remindOptions;

class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> with WidgetsBindingObserver {
  ({bool? notifications, bool? exactAlarms}) _perm = (notifications: null, exactAlarms: null);
  bool _googleBusy = false, _signOutBusy = false, _exportBusy = false, _refreshBusy = false;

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
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadPerm(); // user may have changed it in system settings
  }

  Future<void> _loadPerm() async {
    final p = await NotificationService.instance.permissionStatus();
    if (mounted) setState(() => _perm = p);
  }

  // ------------------------------------------------------------------ actions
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
      showToast(o.merged > 0 ? 'Signed in with Google · ${o.merged} task${o.merged == 1 ? '' : 's'} moved' : 'Signed in with Google');
    }
  }

  Future<void> _signOut() async {
    final yes = await showConfirmDialog(
      context,
      title: 'Sign out?',
      message: 'Your tasks stay safe in your account. This phone goes back to an empty guest session until you sign in again.',
      confirmLabel: 'Sign out',
      icon: Icons.logout_rounded,
    );
    if (yes != true || !mounted) return;
    setState(() => _signOutBusy = true);
    await appState.signOut();
    if (!mounted) return;
    setState(() => _signOutBusy = false);
    showToast('Signed out');
  }

  Future<void> _refresh() async {
    setState(() => _refreshBusy = true);
    await appState.refresh();
    if (!mounted) return;
    setState(() => _refreshBusy = false);
    showToast(appState.error == null ? 'Up to date' : appState.error!, error: appState.error != null);
  }

  Future<void> _openNotifications() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const NotificationsSheet(),
    );
    if (mounted) _loadPerm();
  }

  Future<void> _pickRemind() async {
    final v = await showOptionSheet<int>(
      context,
      title: 'Default reminder',
      options: remindOptions,
      selected: remindOptions.containsKey(appState.defaultRemind) ? appState.defaultRemind : 0,
      footer: 'Used as the starting value whenever you add a new task.',
    );
    if (v != null) {
      HapticFeedback.selectionClick();
      appState.setDefaultRemind(v);
    }
  }

  Future<void> _pickSnooze() async {
    final v = await showOptionSheet<int>(
      context,
      title: 'Snooze length',
      options: {for (final m in snoozeLengthOptions) m: '$m minutes'},
      selected: snoozeLengthOptions.contains(appState.snoozeMinutes) ? appState.snoozeMinutes : defaultSnoozeMinutes,
      footer: 'The first “Snooze” button on an alarm. A “Snooze 1 hour” button is always there too.',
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
    showToast('Saved on this phone — it will sync to your account when you’re back online', error: true);
  }

  Future<void> _pickPlanningTime() async {
    final p = appState.planning;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: p.hour, minute: p.minute),
      helpText: 'When should I remind you?',
    );
    if (t == null || !mounted) return;
    await _setPlanning(p.copyWith(hour: t.hour, minute: t.minute));
  }

  Future<void> _pickPlanningWindow() async {
    final p = appState.planning;
    final v = await showOptionSheet<int>(
      context,
      title: 'Planning window',
      options: {for (final m in planningWindowOptions) m: '$m minutes'},
      selected: planningWindowOptions.contains(p.windowMinutes) ? p.windowMinutes : PlanningSettings.defaults.windowMinutes,
      footer: 'How long the planning time stays open. If tomorrow is still empty at the end you get a “last call”.',
    );
    if (v != null && mounted) await _setPlanning(p.copyWith(windowMinutes: v));
  }

  Widget _planningGroup(int index) {
    final b = Theme.of(context).brightness;
    final scheme = Theme.of(context).colorScheme;
    final p = appState.planning;
    return SettingsGroup(
      caption: 'Planning',
      index: index,
      children: [
        SettingsRow(
          key: const ValueKey('planning-toggle'),
          icon: Icons.edit_calendar_rounded,
          title: 'Daily planning reminder',
          subtitle: p.enabled ? '${p.summary} · reminds you to add tomorrow’s tasks' : 'A nudge each evening to add tomorrow’s tasks',
          color: AppColors.tomorrow(b),
          showChevron: false,
          trailing: Switch(value: p.enabled, onChanged: (v) => _setPlanning(p.copyWith(enabled: v))),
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
                    Divider(height: 1, thickness: 1, indent: 62, color: scheme.outlineVariant.withValues(alpha: 0.5)),
                    SettingsRow(
                      key: const ValueKey('planning-time'),
                      icon: Icons.schedule_rounded,
                      title: 'Start time',
                      color: AppColors.tomorrow(b),
                      value: timeLabel(DateTime(2000, 1, 1, p.hour, p.minute)),
                      onTap: _pickPlanningTime,
                    ),
                    Divider(height: 1, thickness: 1, indent: 62, color: scheme.outlineVariant.withValues(alpha: 0.5)),
                    SettingsRow(
                      key: const ValueKey('planning-window'),
                      icon: Icons.timelapse_rounded,
                      title: 'Window',
                      color: AppColors.tomorrow(b),
                      value: '${p.windowMinutes} min',
                      onTap: _pickPlanningWindow,
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _pickVoiceLanguage() async {
    final v = await showOptionSheet<String>(
      context,
      title: 'Voice language',
      options: const {'bn': 'বাংলা (Bangla)', 'en': 'English'},
      selected: appState.voiceLanguage,
      footer: 'The language the microphone listens for when you add a task by voice. You can also switch it on the voice screen.',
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
      showToast("Couldn't open the share sheet — your data was copied to the clipboard");
    }
    if (mounted) setState(() => _exportBusy = false);
  }

  Future<void> _delete() async {
    final done = await showAppDialog<bool>(context, barrierDismissible: false, builder: (_) => DeleteAccountDialog(isGuest: appState.isGuest));
    if (done == true) showToast('Account deleted');
  }

  Future<void> _link(Future<bool> Function() opener) async {
    if (!await opener()) showToast("Couldn't open that — please try again", error: true);
  }

  Future<void> _rate() async {
    final ok = await openStoreListing();
    if (ok || !mounted) return;
    await showInfoDialog(
      context,
      icon: Icons.star_rounded,
      title: "Remindly isn't on the store yet",
      message: 'Once it is published you will be able to rate it here. Thank you for the support!',
      buttonLabel: 'OK',
    );
  }

  Future<void> _share() async {
    if (!await shareApp()) showToast("Couldn't open the share sheet", error: true);
  }

  // ------------------------------------------------------------------ hero
  Widget _heroButtons() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilledButton.icon(
        onPressed: () => showAuthSheet(context, signUp: true),
        style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.navy, padding: const EdgeInsets.symmetric(vertical: 14)),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Create account', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => showAuthSheet(context, signUp: false),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white60), padding: const EdgeInsets.symmetric(vertical: 12)),
            icon: const Icon(Icons.login_rounded, size: 18),
            label: const Text('Sign in'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: _googleBusy ? null : _google,
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white60), padding: const EdgeInsets.symmetric(vertical: 12)),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: _googleBusy
                  ? const SizedBox(key: ValueKey('b'), height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                  : const Row(key: ValueKey('g'), mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.g_mobiledata_rounded, size: 28),
                      Flexible(child: Text('Google', overflow: TextOverflow.ellipsis)),
                    ]),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      LegalLinksText(
        prefix: 'By continuing you agree to our ',
        style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.8), height: 1.35),
        linkColor: Colors.white,
      ),
    ]);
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
          Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.person_outline_rounded, color: Colors.white),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text("You're using Remindly as a guest",
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, height: 1.2)),
            ),
          ]),
          const SizedBox(height: 10),
          Text(
            'Your tasks are saved on this phone only. Create an account to sync them across all your devices.',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.4),
          ),
          const SizedBox(height: 16),
          _heroButtons(),
        ],
      );
    } else {
      final initial = (u?.name.trim().isNotEmpty ?? false) ? u!.name.trim()[0].toUpperCase() : '?';
      content = Row(key: const ValueKey('account'), children: [
        Container(
          padding: const EdgeInsets.all(2.5),
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: _Avatar(initial: initial, picture: u?.picture),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(u?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(u?.email ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: 0.88))),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              const _HeroPill(
                key: ValueKey('pill-synced'),
                leading: StatusDot(color: AppColors.aqua),
                label: 'Synced',
              ),
              ..._methodPill(u),
            ]),
          ]),
        ),
      ]);
    }

    return FadeSlideIn(
      child: Container(
        margin: const EdgeInsets.only(bottom: 22),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: AppColors.heroGradient,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [BoxShadow(color: AppColors.navy.withValues(alpha: dark ? 0.5 : 0.28), blurRadius: 22, offset: const Offset(0, 10))],
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(duration: const Duration(milliseconds: 300), child: content),
        ),
      ),
    );
  }

  /// The "how you signed in" pill (see [signInPillFor]).
  List<Widget> _methodPill(SessionUser? u) {
    final kind = signInPillFor(method: appState.signInMethod, provider: u?.provider ?? 'password', hasGoogle: u?.hasGoogle ?? false);
    return [
      switch (kind) {
        SignInPill.google => const _HeroPill(key: ValueKey('pill-google'), leading: _GoogleG(), label: 'Signed in with Google'),
        SignInPill.both => const _HeroPill(
            key: ValueKey('pill-both'),
            leading: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.mail_outline_rounded, size: 14, color: Colors.white),
              SizedBox(width: 3),
              _GoogleG(),
            ]),
            label: 'Email + Google',
          ),
        SignInPill.email => const _HeroPill(
            key: ValueKey('pill-email'),
            leading: Icon(Icons.mail_outline_rounded, size: 14, color: Colors.white),
            label: 'Signed in with email',
          ),
      },
    ];
  }

  // ------------------------------------------------------------------ groups
  Widget _accountGroup() {
    final u = appState.user;
    final google = u?.isGoogle ?? false;
    final note = u == null ? null : accountNoteFor(provider: u.provider, hasGoogle: u.hasGoogle);
    return SettingsGroup(
      caption: 'Account',
      index: 1,
      children: [
        SettingsRow(
          icon: Icons.edit_outlined,
          title: 'Change name',
          value: appState.user?.name,
          onTap: () async {
            final ok = await showAppDialog<bool>(context, builder: (_) => const _NameDialog());
            if (ok == true) showToast('Name updated');
          },
        ),
        if (note != null)
          Padding(
            key: ValueKey(note == AccountNote.googleOnly ? 'google-info' : 'both-info'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline_rounded, size: 18, color: Theme.of(context).colorScheme.outline),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  accountNoteText(note),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13, height: 1.35),
                ),
              ),
            ]),
          ),
        // A Google-only account has no password of its own, so there is nothing to change.
        if (!google)
          SettingsRow(
            icon: Icons.key_rounded,
            title: 'Change password',
            onTap: () async {
              final ok = await showAppDialog<bool>(context, builder: (_) => const _PasswordDialog());
              if (ok == true) showToast('Password changed');
            },
          ),
        SettingsRow(icon: Icons.logout_rounded, title: 'Sign out', destructive: true, busy: _signOutBusy, showChevron: false, onTap: _signOut),
      ],
    );
  }

  Widget _notificationsRow() {
    final scheme = Theme.of(context).colorScheme;
    final n = _perm.notifications, e = _perm.exactAlarms;
    final bad = n == false || e == false;
    final unknown = n == null && e == null;
    final color = unknown ? scheme.outline : (bad ? scheme.error : AppColors.done(Theme.of(context).brightness));
    final text = unknown ? 'Managed by the system' : (bad ? 'Needs permission' : 'All set — alarms will ring');
    return SettingsRow(
      icon: Icons.notifications_active_outlined,
      title: 'Notifications & alarms',
      color: AppColors.tomorrow(Theme.of(context).brightness),
      onTap: _openNotifications,
      subtitleWidget: Row(children: [
        StatusDot(color: color),
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: color, fontWeight: FontWeight.w600))),
      ]),
    );
  }

  Widget _preferencesGroup(int index) {
    final b = Theme.of(context).brightness;
    return SettingsGroup(
      caption: 'Preferences',
      index: index,
      children: [
        SettingsControlRow(
          icon: Icons.palette_outlined,
          title: 'Appearance',
          child: ValueListenableBuilder<ThemeMode>(
            valueListenable: appState.themeMode,
            builder: (context, mode, _) => SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_rounded, size: 18), label: Text('System')),
                  ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_rounded, size: 18), label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_rounded, size: 18), label: Text('Dark')),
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
        _notificationsRow(),
        SettingsRow(
          icon: Icons.alarm_rounded,
          title: 'Default reminder',
          color: AppColors.today(b),
          value: remindOptions[appState.defaultRemind] ?? remindOptions[0],
          onTap: _pickRemind,
        ),
        SettingsRow(
          icon: Icons.snooze_rounded,
          title: 'Snooze length',
          color: AppColors.tomorrow(b),
          value: '${appState.snoozeMinutes} min',
          onTap: _pickSnooze,
        ),
        SettingsRow(
          icon: Icons.mic_rounded,
          title: 'Voice language',
          color: AppColors.today(b),
          value: appState.voiceLanguage == 'bn' ? 'বাংলা' : 'English',
          onTap: _pickVoiceLanguage,
        ),
      ],
    );
  }

  Widget _privacyGroup(int index) => SettingsGroup(
        caption: 'Data & privacy',
        index: index,
        children: [
          SettingsRow(icon: Icons.ios_share_rounded, title: 'Export my data', subtitle: 'A JSON copy of your tasks and goals', busy: _exportBusy, onTap: _export),
          SettingsRow(icon: Icons.privacy_tip_outlined, title: 'Privacy Policy', onTap: () => _link(openPrivacy)),
          SettingsRow(icon: Icons.description_outlined, title: 'Terms of Service', onTap: () => _link(openTerms)),
          SettingsRow(
            icon: Icons.delete_forever_rounded,
            title: appState.isGuest ? 'Delete all my data' : 'Delete account',
            subtitle: 'Permanent — this cannot be undone',
            destructive: true,
            onTap: _delete,
          ),
        ],
      );

  Widget _helpGroup(int index) {
    final b = Theme.of(context).brightness;
    return SettingsGroup(
      caption: 'Help & feedback',
      index: index,
      children: [
        SettingsRow(
          icon: Icons.mail_outline_rounded,
          title: 'Contact support',
          color: AppColors.today(b),
          onTap: () => _link(() => composeSupportMail(subject: 'Remindly support')),
        ),
        SettingsRow(
          icon: Icons.rate_review_outlined,
          title: 'Send feedback',
          color: AppColors.tomorrow(b),
          onTap: () => _link(() => composeSupportMail(subject: 'Remindly feedback', note: 'What would make Remindly better?')),
        ),
        SettingsRow(icon: Icons.star_outline_rounded, title: 'Rate Remindly', color: AppColors.amber, onTap: _rate),
        SettingsRow(icon: Icons.share_outlined, title: 'Share Remindly', color: AppColors.today(b), onTap: _share),
      ],
    );
  }

  Widget _aboutGroup(int index) => SettingsGroup(
        caption: 'About',
        index: index,
        children: [
          SettingsRow(icon: Icons.info_outline_rounded, title: 'Version', value: '${AppInfo.version} (${AppInfo.build})', showChevron: false),
          SettingsRow(
            icon: Icons.code_rounded,
            title: 'Open-source licenses',
            onTap: () => showLicensePage(context: context, applicationName: appName, applicationVersion: AppInfo.version),
          ),
          SettingsRow(icon: Icons.refresh_rounded, title: 'Refresh data', busy: _refreshBusy, showChevron: false, onTap: _refresh),
          if (kDebugMode) SettingsRow(icon: Icons.dns_outlined, title: 'Server', subtitle: apiUrl, showChevron: false),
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
          primary: false,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
          children: [
            _hero(),
            if (!guest) _accountGroup(),
            _preferencesGroup(guest ? i++ : 2),
            _planningGroup(guest ? i++ : 3),
            _privacyGroup(guest ? i++ : 4),
            _helpGroup(guest ? i++ : 5),
            _aboutGroup(guest ? i++ : 6),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Center(child: Text(AppInfo.label, style: TextStyle(fontSize: 12, color: scheme.outline))),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------- sheets & dialogs (own their controllers)

/// Notification / exact-alarm permission status with the existing "Allow" and "Send test alarm" actions.
class NotificationsSheet extends StatefulWidget {
  const NotificationsSheet({super.key});

  @override
  State<NotificationsSheet> createState() => _NotificationsSheetState();
}

class _NotificationsSheetState extends State<NotificationsSheet> with WidgetsBindingObserver {
  ({bool? notifications, bool? exactAlarms}) _perm = (notifications: null, exactAlarms: null);
  bool _permBusy = false, _testBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final p = await NotificationService.instance.permissionStatus();
    if (mounted) setState(() => _perm = p);
  }

  Future<void> _request() async {
    setState(() => _permBusy = true);
    await NotificationService.instance.requestPermissions();
    await _load();
    if (mounted) setState(() => _permBusy = false);
  }

  Future<void> _test() async {
    setState(() => _testBusy = true);
    final ok = await NotificationService.instance.scheduleTest(seconds: 5);
    if (!mounted) return;
    setState(() => _testBusy = false);
    showToast(ok ? 'Test alarm set — it rings in 5 seconds. Try locking your screen.' : "Alarms aren't available on this platform", error: !ok);
  }

  Widget _row(String label, bool? granted) {
    final scheme = Theme.of(context).colorScheme;
    final text = granted == null ? 'Managed by the system' : (granted ? 'Allowed' : 'Not allowed');
    final color = granted == null ? scheme.outline : (granted ? AppColors.done(Theme.of(context).brightness) : scheme.error);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Icon(granted == false ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: TextStyle(color: color, fontWeight: FontWeight.w700))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final needsPerm = _perm.notifications == false || _perm.exactAlarms == false;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Notifications & alarms', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('Remindly needs these to ring on time, even when the app is closed.', style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          _row('Notifications', _perm.notifications),
          _row('Exact alarms', _perm.exactAlarms),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (needsPerm)
              FilledButton.tonalIcon(
                onPressed: _permBusy ? null : _request,
                icon: _permBusy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Icon(Icons.shield_outlined, size: 18),
                label: const Text('Allow'),
              ),
            OutlinedButton.icon(
              onPressed: _testBusy ? null : _test,
              icon: _testBusy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Icon(Icons.alarm_add_rounded, size: 18),
              label: const Text('Send test alarm'),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Permanent deletion. The red button stays disabled until the user types DELETE.
class DeleteAccountDialog extends StatelessWidget {
  const DeleteAccountDialog({super.key, required this.isGuest});
  final bool isGuest;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppFormDialog<TextEditingController>(
      icon: Icons.warning_amber_rounded,
      tone: AppDialogTone.danger,
      title: isGuest ? 'Delete all my data?' : 'Delete your account?',
      message: isGuest
          ? 'This permanently deletes all your tasks and goals stored on our server for this phone. It cannot be undone.'
          : 'This permanently deletes your account, all your tasks and goals. Because your account is synced, they will be removed from all your devices too. It cannot be undone.',
      confirmLabel: isGuest ? 'Delete everything' : 'Delete account',
      create: TextEditingController.new,
      dispose: (c) => c.dispose(),
      canSubmit: (c) => deleteConfirmed(c.text),
      builder: (context, c, scope) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('Type DELETE to confirm', style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        TextField(
          controller: c,
          enabled: !scope.busy,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) => scope.rebuild(),
          onSubmitted: (_) => scope.submit(),
          decoration: fieldDecoration(context, 'DELETE'),
        ),
      ]),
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
      child: Text(initial, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.navy)),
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
                loadingBuilder: (_, child, progress) => progress == null ? child : fallback,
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
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          leading,
          const SizedBox(width: 6),
          Flexible(
            child: Text(label,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}

/// A small white badge with a bold "G" (no asset or package needed).
class _GoogleG extends StatelessWidget {
  const _GoogleG();

  @override
  Widget build(BuildContext context) => Container(
        width: 16,
        height: 16,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        child: const Text('G', style: TextStyle(color: Color(0xFF4285F4), fontSize: 11, fontWeight: FontWeight.w900, height: 1)),
      );
}

/// "Google sign-in needs setup": an info dialog with the Firebase steps as a numbered list.
Future<void> showGoogleSetupDialog(BuildContext context) {
  final muted = Theme.of(context).colorScheme.onSurfaceVariant;
  return showInfoDialog(
    context,
    icon: Icons.settings_suggest_rounded,
    title: 'Google sign-in needs setup',
    buttonLabel: 'Got it',
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const AppDialogStep(number: 1, text: 'Firebase console → Authentication → Get started → Sign-in method → enable Google.'),
      const AppDialogStep(
        number: 2,
        text: "Project settings → Your apps → add an Android app with this app's package name and your SHA-1 / SHA-256 "
            '(debug key: cd android && ./gradlew signingReport). Add an iOS app too if you build for iOS.',
      ),
      const AppDialogStep(
        number: 3,
        text: 'Copy apiKey, appId and messagingSenderId from the generated google-services.json and run the app with '
            '--dart-define=FIREBASE_API_KEY=… --dart-define=FIREBASE_ANDROID_APP_ID=… --dart-define=FIREBASE_MESSAGING_SENDER_ID=…',
      ),
      Text('Email and password sign-in works without any of this.', style: TextStyle(color: muted, fontSize: 13)),
    ]),
  );
}

class _NameDialog extends StatelessWidget {
  const _NameDialog();

  @override
  Widget build(BuildContext context) {
    return AppFormDialog<TextEditingController>(
      icon: Icons.edit_rounded,
      title: 'Change name',
      message: 'This is how your name appears in the app.',
      confirmLabel: 'Save',
      create: () => TextEditingController(text: appState.user?.name),
      dispose: (c) => c.dispose(),
      validate: (c) => c.text.trim().isEmpty ? 'Enter a name' : null,
      builder: (context, c, scope) => TextField(
        controller: c,
        autofocus: true,
        enabled: !scope.busy,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onChanged: (_) => scope.rebuild(),
        onSubmitted: (_) => scope.submit(),
        decoration: fieldDecoration(context, 'Name', icon: Icons.person_outline_rounded),
      ),
      onSubmit: (c) => appState.updateName(c.text.trim()),
    );
  }
}

class _PasswordDialog extends StatelessWidget {
  const _PasswordDialog();

  @override
  Widget build(BuildContext context) {
    return AppFormDialog<({TextEditingController old, TextEditingController next})>(
      icon: Icons.key_rounded,
      title: 'Change password',
      message: 'Use at least 6 characters.',
      confirmLabel: 'Change',
      create: () => (old: TextEditingController(), next: TextEditingController()),
      dispose: (f) {
        f.old.dispose();
        f.next.dispose();
      },
      validate: (f) => (f.old.text.isEmpty || f.next.text.length < 6) ? 'Enter your current password and a new one (6+ characters)' : null,
      builder: (context, f, scope) => Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: f.old,
          obscureText: true,
          enabled: !scope.busy,
          onChanged: (_) => scope.rebuild(),
          decoration: fieldDecoration(context, 'Current password', icon: Icons.lock_outline_rounded),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: f.next,
          obscureText: true,
          enabled: !scope.busy,
          textInputAction: TextInputAction.done,
          onChanged: (_) => scope.rebuild(),
          onSubmitted: (_) => scope.submit(),
          decoration: fieldDecoration(context, 'New password', icon: Icons.lock_rounded),
        ),
      ]),
      onSubmit: (f) => appState.changePassword(f.old.text, f.next.text),
    );
  }
}

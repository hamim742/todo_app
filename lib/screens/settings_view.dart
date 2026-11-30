import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../main.dart';
import '../models/models.dart';
import '../services/app_links.dart';
import '../services/links.dart';
import '../services/notification_service.dart';
import '../services/snooze.dart';
import '../theme.dart';
import '../utils/sign_in_method.dart';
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
      await showDialog<void>(context: context, builder: (_) => const _GoogleSetupDialog());
    } else if (o.error != null) {
      showToast(o.error!, error: true);
    } else if (o.ok) {
      showToast(o.merged > 0 ? 'Signed in with Google · ${o.merged} task${o.merged == 1 ? '' : 's'} moved' : 'Signed in with Google');
    }
  }

  Future<void> _signOut() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Your tasks stay safe in your account. This phone goes back to an empty guest session until you sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
        ],
      ),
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
    final done = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => DeleteAccountDialog(isGuest: appState.isGuest));
    if (done == true) showToast('Account deleted');
  }

  Future<void> _link(Future<bool> Function() opener) async {
    if (!await opener()) showToast("Couldn't open that — please try again", error: true);
  }

  Future<void> _rate() async {
    final ok = await openStoreListing();
    if (ok || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.star_rounded, size: 32),
        title: const Text("Remindly isn't on the store yet"),
        content: const Text('Once it is published you will be able to rate it here. Thank you for the support!'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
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
                leading: StatusDot(color: Color(0xFF4ADE80)),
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
          onTap: () => showDialog<void>(context: context, builder: (_) => const _NameDialog()),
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
            onTap: () => showDialog<void>(context: context, builder: (_) => const _PasswordDialog()),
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
    final color = unknown ? scheme.outline : (bad ? scheme.error : AppColors.green);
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
            _privacyGroup(guest ? i++ : 3),
            _helpGroup(guest ? i++ : 4),
            _aboutGroup(guest ? i++ : 5),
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
    final color = granted == null ? scheme.outline : (granted ? AppColors.green : scheme.error);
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
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key, required this.isGuest});
  final bool isGuest;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _c = TextEditingController();
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    final e = await appState.deleteAccount();
    if (!mounted) return;
    if (e == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _err = e;
      });
      showToast(e, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = deleteConfirmed(_c.text) && !_busy;
    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: scheme.error, size: 32),
      title: Text(widget.isGuest ? 'Delete all my data?' : 'Delete your account?'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            widget.isGuest
                ? 'This permanently deletes all your tasks and goals stored on our server for this phone. It cannot be undone.'
                : 'This permanently deletes your account, all your tasks and goals. Because your account is synced, they will be removed from all your devices too. It cannot be undone.',
            style: const TextStyle(height: 1.4),
          ),
          const SizedBox(height: 16),
          Text('Type DELETE to confirm', style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          TextField(
            controller: _c,
            enabled: !_busy,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
            decoration: fieldDecoration(context, 'DELETE', error: _err),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          onPressed: enabled ? _delete : null,
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          child: _busy
              ? SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: scheme.onError))
              : Text(widget.isGuest ? 'Delete everything' : 'Delete account'),
        ),
      ],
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

class _GoogleSetupDialog extends StatelessWidget {
  const _GoogleSetupDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Google sign-in needs setup'),
      content: const SingleChildScrollView(
        child: Text(
          '1. Firebase console → Authentication → Get started → Sign-in method → enable Google.\n\n'
          '2. Project settings → Your apps → add an Android app with this app\'s package name and your SHA-1 / SHA-256 '
          '(debug key: cd android && ./gradlew signingReport). Add an iOS app too if you build for iOS.\n\n'
          '3. Copy apiKey, appId and messagingSenderId from the generated google-services.json and run the app with '
          '--dart-define=FIREBASE_API_KEY=… --dart-define=FIREBASE_ANDROID_APP_ID=… --dart-define=FIREBASE_MESSAGING_SENDER_ID=…\n\n'
          'Email and password sign-in works without any of this.',
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Got it'))],
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(text: appState.user?.name);
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _c.text.trim();
    if (name.isEmpty) {
      setState(() => _err = 'Enter a name');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    final e = await appState.updateName(name);
    if (!mounted) return;
    if (e == null) {
      Navigator.pop(context);
      showToast('Name updated');
    } else {
      setState(() {
        _busy = false;
        _err = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change name'),
      content: TextField(
        controller: _c,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: fieldDecoration(context, 'Name', error: _err),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: _busy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Text('Save'),
        ),
      ],
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_old.text.isEmpty || _new.text.length < 6) {
      setState(() => _err = 'Enter your current password and a new one (6+ characters)');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    final e = await appState.changePassword(_old.text, _new.text);
    if (!mounted) return;
    if (e == null) {
      Navigator.pop(context);
      showToast('Password changed');
    } else {
      setState(() {
        _busy = false;
        _err = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change password'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _old, obscureText: true, decoration: fieldDecoration(context, 'Current password')),
        const SizedBox(height: 12),
        TextField(controller: _new, obscureText: true, decoration: fieldDecoration(context, 'New password', error: _err)),
      ]),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: _busy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Text('Change'),
        ),
      ],
    );
  }
}

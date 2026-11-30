import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../main.dart';
import '../services/notification_service.dart';
import '../services/snooze.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'auth_sheet.dart';
import 'task_form.dart' show remindOptions;

const appVersion = '1.0.0';

class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> with WidgetsBindingObserver {
  ({bool? notifications, bool? exactAlarms}) _perm = (notifications: null, exactAlarms: null);
  bool _googleBusy = false, _signOutBusy = false, _permBusy = false, _testBusy = false, _refreshBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPerm();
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

  Future<void> _requestPerm() async {
    setState(() => _permBusy = true);
    await NotificationService.instance.requestPermissions();
    await _loadPerm();
    if (mounted) setState(() => _permBusy = false);
  }

  Future<void> _testAlarm() async {
    setState(() => _testBusy = true);
    final ok = await NotificationService.instance.scheduleTest(seconds: 5);
    if (!mounted) return;
    setState(() => _testBusy = false);
    showToast(ok ? 'Test alarm set — it rings in 5 seconds. Try locking your screen.' : "Alarms aren't available on this platform", error: !ok);
  }

  Future<void> _refresh() async {
    setState(() => _refreshBusy = true);
    await appState.refresh();
    if (!mounted) return;
    setState(() => _refreshBusy = false);
    showToast(appState.error == null ? 'Up to date' : appState.error!, error: appState.error != null);
  }

  // ------------------------------------------------------------------ cards
  Widget _card(int i, IconData icon, String title, List<Widget> children, {Color? color}) {
    final scheme = Theme.of(context).colorScheme;
    return FadeSlideIn(
      index: i,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 20, color: color ?? scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: color ?? scheme.primary)),
              ),
            ]),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _spinnerOr(bool busy, Widget child) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: busy ? const SizedBox(key: ValueKey('b'), height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : child,
      );

  Widget _accountCard() {
    final scheme = Theme.of(context).colorScheme;
    final u = appState.user;
    if (appState.isGuest) {
      return _card(0, Icons.account_circle_outlined, 'Account', [
        Text('Using as a guest', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(
          'Your tasks are saved on this phone only. Create an account to sync them across devices.',
          style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => showAuthSheet(context, signUp: true),
          icon: const Icon(Icons.person_add_alt_1_rounded),
          label: const Text('Create account'),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => showAuthSheet(context, signUp: false),
              icon: const Icon(Icons.login_rounded),
              label: const Text('Sign in'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: _googleBusy ? null : _google,
              child: _spinnerOr(
                _googleBusy,
                const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.g_mobiledata_rounded, size: 28),
                  SizedBox(width: 2),
                  Flexible(child: Text('Google', overflow: TextOverflow.ellipsis)),
                ]),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        Text('Continue with Google', style: TextStyle(fontSize: 11.5, color: scheme.outline)),
      ]);
    }

    final initial = (u?.name.trim().isNotEmpty ?? false) ? u!.name.trim()[0].toUpperCase() : '?';
    return _card(0, Icons.account_circle_outlined, 'Account', [
      Row(children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: scheme.primaryContainer,
          foregroundImage: (u?.picture != null && u!.picture!.isNotEmpty) ? NetworkImage(u.picture!) : null,
          child: Text(initial, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: scheme.onPrimaryContainer)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(u?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            Text(u?.email ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant)),
          ]),
        ),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        Icon(Icons.cloud_done_outlined, size: 16, color: AppColors.green),
        const SizedBox(width: 6),
        Expanded(
          child: Text('Synced across your devices',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
        ),
      ]),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          onPressed: () => showDialog<void>(context: context, builder: (_) => const _NameDialog()),
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: const Text('Change name'),
        ),
        OutlinedButton.icon(
          onPressed: () => showDialog<void>(context: context, builder: (_) => const _PasswordDialog()),
          icon: const Icon(Icons.key_rounded, size: 18),
          label: const Text('Change password'),
        ),
        OutlinedButton.icon(
          onPressed: _signOutBusy ? null : _signOut,
          style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
          icon: _spinnerOr(_signOutBusy, const Icon(Icons.logout_rounded, size: 18)),
          label: const Text('Sign out'),
        ),
      ]),
    ]);
  }

  Widget _appearanceCard() => _card(1, Icons.palette_outlined, 'Appearance', [
        ValueListenableBuilder<ThemeMode>(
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
              onSelectionChanged: (s) => appState.setThemeMode(s.first),
            ),
          ),
        ),
      ]);

  Widget _permRow(String label, bool? granted) {
    final scheme = Theme.of(context).colorScheme;
    final text = granted == null ? 'Managed by the system' : (granted ? 'Allowed' : 'Not allowed');
    final color = granted == null ? scheme.outline : (granted ? AppColors.green : scheme.error);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Icon(granted == false ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(color: color, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  Widget _notificationsCard() {
    final needsPerm = _perm.notifications == false || _perm.exactAlarms == false;
    return _card(2, Icons.notifications_active_outlined, 'Notifications & alarms', [
      _permRow('Notifications', _perm.notifications),
      _permRow('Exact alarms', _perm.exactAlarms),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (needsPerm)
          FilledButton.tonalIcon(
            onPressed: _permBusy ? null : _requestPerm,
            icon: _spinnerOr(_permBusy, const Icon(Icons.shield_outlined, size: 18)),
            label: const Text('Allow'),
          ),
        OutlinedButton.icon(
          onPressed: _testBusy ? null : _testAlarm,
          icon: _spinnerOr(_testBusy, const Icon(Icons.alarm_add_rounded, size: 18)),
          label: const Text('Send test alarm'),
        ),
      ]),
    ]);
  }

  Widget _defaultsCard() => _card(3, Icons.tune_rounded, 'Defaults', [
        DropdownButtonFormField<int>(
          key: ValueKey(appState.defaultRemind),
          isExpanded: true,
          initialValue: remindOptions.containsKey(appState.defaultRemind) ? appState.defaultRemind : 0,
          decoration: fieldDecoration(context, 'Default reminder', icon: Icons.notifications_active_outlined),
          items: [for (final e in remindOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => appState.setDefaultRemind(v ?? 0),
        ),
        const SizedBox(height: 8),
        Text('Used as the starting value whenever you add a new task.',
            style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 18),
        DropdownButtonFormField<int>(
          key: ValueKey('snooze-${appState.snoozeMinutes}'),
          isExpanded: true,
          initialValue: snoozeLengthOptions.contains(appState.snoozeMinutes) ? appState.snoozeMinutes : defaultSnoozeMinutes,
          decoration: fieldDecoration(context, 'Snooze length', icon: Icons.snooze_rounded),
          items: [for (final m in snoozeLengthOptions) DropdownMenuItem(value: m, child: Text('$m minutes'))],
          onChanged: (v) => appState.setSnoozeMinutes(v ?? defaultSnoozeMinutes),
        ),
        const SizedBox(height: 8),
        Text('The first “Snooze” button on an alarm. A “Snooze 1 hour” button is always there too.',
            style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ]);

  Widget _aboutCard() {
    final scheme = Theme.of(context).colorScheme;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 70, child: Text(k, style: TextStyle(color: scheme.onSurfaceVariant))),
            Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );
    return _card(4, Icons.info_outline_rounded, 'About', [
      row('App', 'To-Do & Reminders'),
      row('Version', appVersion),
      row('Server', apiUrl),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _refreshBusy ? null : _refresh,
        icon: _spinnerOr(_refreshBusy, const Icon(Icons.refresh_rounded, size: 18)),
        label: const Text('Refresh data'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    // The tab body is a const widget, so it must listen itself or it would never see sign-in/out.
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) => ListView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
        children: [_accountCard(), _appearanceCard(), _notificationsCard(), _defaultsCard(), _aboutCard()],
      ),
    );
  }
}

// ---------------------------------------------------------------------- dialogs (own their controllers)

class _GoogleSetupDialog extends StatelessWidget {
  const _GoogleSetupDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Google sign-in needs setup'),
      content: const SingleChildScrollView(
        child: Text(
          '1. In Google Cloud Console create a "Web application" OAuth client and an "Android" OAuth client '
          '(use this app\'s package name and your SHA-1 fingerprint).\n\n'
          '2. Put the Web client ID in the backend\'s GOOGLE_CLIENT_IDS.\n\n'
          '3. Run the app with --dart-define=GOOGLE_SERVER_CLIENT_ID=<that Web client ID>.\n\n'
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

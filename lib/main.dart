import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'l10n/lang.dart';
import 'screens/alarm_screen.dart';
import 'screens/home_screen.dart';
import 'screens/weekly_report_screen.dart';
import 'services/monitoring.dart';
import 'services/notification_service.dart';
import 'state/app_state.dart';
import 'theme.dart';

final appState = AppState();
final messengerKey = GlobalKey<ScaffoldMessengerState>();
final navigatorKey = GlobalKey<NavigatorState>();

void showToast(String message, {bool error = false}) {
  final m = messengerKey.currentState;
  if (m == null) return;
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // success: navy card with a sky check; error: rose
        content: Row(
          children: [
            Icon(
              error ? Icons.error_outline_rounded : Icons.check_circle_rounded,
              size: 20,
              color: error ? Colors.white : AppColors.sky,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
        backgroundColor: error ? AppColors.rose : AppColors.navy,
        duration: const Duration(seconds: 3),
      ),
    );
}

void showUndo(String message, VoidCallback onUndo, {Duration? duration}) {
  final m = messengerKey.currentState;
  if (m == null) return;
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message, maxLines: 1, overflow: TextOverflow.ellipsis),
        duration: duration ?? AppState.undoWindow,
        action: SnackBarAction(
          label: tr('Undo', 'ফিরিয়ে আনুন'),
          onPressed: onUndo,
        ),
      ),
    );
}

/// The orientations the app allows (also android:screenOrientation="portrait" in AndroidManifest.xml).
const portraitOnly = [DeviceOrientation.portraitUp];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // crash reporting: only when the build has a SENTRY_DSN (release.env); otherwise a no-op
  await initMonitoring();
  // phone layouts only: turning the phone sideways squeezed the forms and the alarm screen
  await SystemChrome.setPreferredOrientations(portraitOnly);
  if (!kIsWeb) await NotificationService.instance.init();
  // a new install starts in Bangla in Bangladesh and in English elsewhere; a language the user picked is kept
  final timeZone = await _deviceTimeZone();
  if (timeZone != null &&
      timeZone != 'Asia/Dhaka' &&
      timeZone != 'Asia/Dacca') {
    AppState.defaultHijriAdjust = 0;
  }
  defaultAppLang = langForRegion(
    timeZone: timeZone,
    locales: WidgetsBinding.instance.platformDispatcher.locales,
  );
  await appState.loadSettings();
  NotificationService.instance.onSnoozed = (id) =>
      appState.onNotificationSnoozed(id);
  NotificationService.instance.onDone = (_) => appState.applyPendingDone();
  // tapping a "plan tomorrow" notification (app open, or cold start) runs the voice → new-task flow
  NotificationService.instance.onPlanTapped = appState.requestPlanTomorrow;
  if (NotificationService.instance.takeLaunchedForPlan()) {
    appState.requestPlanTomorrow();
  }
  // the Friday "weekly report is ready" notification opens the report card
  void openReport() {
    final ctx = navigatorKey.currentContext;
    if (ctx != null) openWeeklyReport(ctx);
  }

  NotificationService.instance.onWeeklyReportTapped = openReport;
  if (NotificationService.instance.takeLaunchedForWeeklyReport()) {
    WidgetsBinding.instance.addPostFrameCallback((_) => openReport());
  }
  // a full-screen alarm (screen locked: the system opens us; app open: shown at once)
  NotificationService.instance.onFullScreenAlarm = showFullScreenAlarm;
  final launchedAlarm = NotificationService.instance.takeLaunchedAlarm();
  if (launchedAlarm != null) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => showFullScreenAlarm(launchedAlarm),
    );
  }
  appState.onSessionExpired = () {
    showToast(
      tr(
        'Session expired — please sign in again',
        'লগইনের মেয়াদ শেষ — আবার লগইন করুন',
      ),
      error: true,
    );
    appState.tabRequest.value = 3; // Settings
  };
  appState.onBadgeEarned = (badge, more) => showToast(
    more > 0
        ? tr(
            'New badge: ${badge.title} (+$more more)',
            'নতুন ব্যাজ: ${badge.title} (আরও ${n(more)}টি)',
          )
        : tr('New badge: ${badge.title}', 'নতুন ব্যাজ: ${badge.title}'),
  );
  runApp(const TodoApp());
  appState.start();
}

class TodoApp extends StatefulWidget {
  const TodoApp({super.key});

  @override
  State<TodoApp> createState() => _TodoAppState();
}

class _TodoAppState extends State<TodoApp> {
  @override
  void initState() {
    super.initState();
    appLang.addListener(_onLanguageChanged);
  }

  @override
  void dispose() {
    appLang.removeListener(_onLanguageChanged);
    super.dispose();
  }

  // Strings are picked with tr(...) at build time, so after a switch every widget must rebuild — without
  // losing state (open tab, scroll, half-typed form).
  void _onLanguageChanged() {
    if (!mounted) return;
    setState(() {});
    rebuildAllElements(context as Element);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appState.themeMode,
      builder: (context, mode, _) => MaterialApp(
        title: tr('Gochano Life', 'গোছানো লাইফ'),
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: messengerKey,
        navigatorKey: navigatorKey,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        locale: appLocale,
        supportedLocales: const [Locale('bn'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        // screens without an app bar (splash, retry) get the same readable status-bar icons
        builder: (context, child) => AnnotatedRegion(
          value: systemBarsFor(Theme.of(context).brightness),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const _Gate(),
      ),
    );
  }
}

/// Splash → home, or a friendly retry screen if the server can't be reached on first launch.
class _Gate extends StatelessWidget {
  const _Gate();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        child: switch (appState.status) {
          StartStatus.starting => const _Splash(key: ValueKey('splash')),
          StartStatus.failed => const _RetryScreen(key: ValueKey('retry')),
          StartStatus.ready => const HomeScreen(key: ValueKey('home')),
        },
      ),
    );
  }
}

class _Splash extends StatefulWidget {
  const _Splash({super.key});

  @override
  State<_Splash> createState() => _SplashState();
}

class _SplashState extends State<_Splash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ScaleTransition(
              scale: Tween(
                begin: 0.92,
                end: 1.06,
              ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
              child: Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.blue.withValues(alpha: 0.4),
                      blurRadius: 26,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.alarm_on_rounded,
                  size: 48,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              tr('Gochano Life', 'গোছানো লাইফ'),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Getting things ready…', 'একটু অপেক্ষা করুন…'),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _RetryScreen extends StatelessWidget {
  const _RetryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.cloud_off_rounded,
                  size: 42,
                  color: scheme.onErrorContainer,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                appState.startError ??
                    tr(
                      "Can't connect to the internet or the server",
                      'ইন্টারনেট বা সার্ভারে সংযোগ হচ্ছে না',
                    ),
                key: const ValueKey('retry-title'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Check that mobile data or Wi-Fi is on, then try again.',
                  'মোবাইল ডাটা বা ওয়াই-ফাই চালু আছে কি না দেখে আবার চেষ্টা করুন।',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              if (kDebugMode) ...[
                const SizedBox(height: 6),
                Text(
                  apiUrl,
                  style: TextStyle(fontSize: 11, color: scheme.outline),
                ),
              ],
              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: appState.start,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr('Try again', 'আবার চেষ্টা করুন')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The phone's time zone id (e.g. "Asia/Dhaka"), or null when it can't be read.
Future<String?> _deviceTimeZone() async {
  if (kIsWeb) return null;
  try {
    return (await FlutterTimezone.getLocalTimezone()).identifier;
  } catch (_) {
    return null;
  }
}

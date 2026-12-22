import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Crash reporting (optional), the app's twin of backend/src/app/lib/monitoring.ts.
///
/// Off unless the build passes `--dart-define=SENTRY_DSN=https://…` (scripts/build-release.sh takes it from
/// release.env). Without it Sentry is never initialised, Flutter's default error handling is untouched and nothing
/// leaves the phone.
///
/// Privacy: errors only (no performance traces, no sessions, no screenshots, no view hierarchy), no default PII, the
/// user reduced to an opaque id, breadcrumbs without their data, and e-mail addresses / tokens scrubbed from every
/// message. Task titles, expenses and ledger names are never attached on purpose.
const String sentryDsn = String.fromEnvironment('SENTRY_DSN');

bool get monitoringEnabled => sentryDsn.isNotEmpty;

final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');
// 64-hex session tokens, JWTs (three base64url parts) and "Bearer …" headers
final _hexToken = RegExp(r'\b[a-fA-F0-9]{32,}\b');
final _jwt = RegExp(r'\beyJ[\w-]+\.[\w-]+\.[\w-]+');
final _bearer = RegExp(r'(Bearer\s+)\S+', caseSensitive: false);

/// Removes e-mail addresses and tokens from free text.
String scrubText(String s) => s
    .replaceAll(_email, '[email]')
    .replaceAllMapped(_bearer, (m) => '${m[1]}[token]')
    .replaceAll(_jwt, '[token]')
    .replaceAll(_hexToken, '[token]');

/// beforeSend: what is left of an event before it leaves the phone.
@visibleForTesting
SentryEvent scrubEvent(SentryEvent event) {
  final id = event.user?.id;
  event.user = id == null ? null : SentryUser(id: id);
  event.request = null;
  final m = event.message;
  if (m != null) {
    event.message = SentryMessage(scrubText(m.formatted));
  }
  for (final e in event.exceptions ?? const <SentryException>[]) {
    final v = e.value;
    if (v != null) e.value = scrubText(v);
  }
  // the app never sets "extra"; drop whatever a plugin might have put there
  // ignore: deprecated_member_use
  event.extra = null;
  event.breadcrumbs = [
    for (final b in event.breadcrumbs ?? const <Breadcrumb>[])
      ?scrubBreadcrumb(b),
  ];
  return event;
}

/// beforeBreadcrumb: keeps the trail (what happened, in order) but never its data.
@visibleForTesting
Breadcrumb? scrubBreadcrumb(Breadcrumb? b) {
  if (b == null) return null;
  b.data = null;
  final m = b.message;
  if (m != null) b.message = scrubText(m);
  return b;
}

/// Applies the privacy settings above (also used by the tests).
@visibleForTesting
void configureMonitoring(SentryFlutterOptions o, {String dsn = sentryDsn}) {
  o
    ..dsn = dsn
    ..environment = kReleaseMode ? 'production' : 'debug'
    ..sendDefaultPii = false
    ..sampleRate = 1.0
    ..tracesSampleRate = 0
    ..attachScreenshot = false
    ..attachViewHierarchy = false
    ..enableAutoSessionTracking = false
    ..enableAutoNativeBreadcrumbs = false
    ..enableUserInteractionBreadcrumbs = false
    ..enableAutoPerformanceTracing = false
    ..maxBreadcrumbs = 30
    ..beforeSend = ((event, hint) => scrubEvent(event))
    ..beforeBreadcrumb = ((b, hint) => scrubBreadcrumb(b));
}

/// Starts crash reporting when a DSN was built in; otherwise does nothing. Sentry then reports uncaught Flutter
/// errors (FlutterError.onError) and uncaught async errors (PlatformDispatcher.onError) — it chains to the handlers
/// that were there before, so debug output stays the same.
Future<void> initMonitoring() async {
  if (!monitoringEnabled) return;
  try {
    await SentryFlutter.init(configureMonitoring);
  } catch (e) {
    debugPrint('Crash reporting could not start: $e');
  }
}

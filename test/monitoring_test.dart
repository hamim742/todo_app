import 'package:app/services/monitoring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('off by default: no SENTRY_DSN in a plain build / test run', () async {
    expect(sentryDsn, isEmpty);
    expect(monitoringEnabled, isFalse);
    await initMonitoring(); // a no-op
    expect(Sentry.isEnabled, isFalse);
  });

  test('scrubText removes e-mails and tokens', () {
    final hex = 'a' * 64;
    expect(
      scrubText('login failed for rahim@example.com with $hex'),
      'login failed for [email] with [token]',
    );
    expect(scrubText('Authorization: Bearer abc.def'), contains('[token]'));
    expect(scrubText('jwt eyJhbGciOi.eyJzdWIiOi.c2lnbmF0dXJl'), 'jwt [token]');
    expect(scrubText('Null check operator'), 'Null check operator');
  });

  test('scrubEvent keeps only an opaque user id and strips data', () {
    final event = SentryEvent(
      user: SentryUser(
        id: 'u_123',
        email: 'rahim@example.com',
        name: 'Rahim',
        ipAddress: '1.2.3.4',
      ),
      message: SentryMessage('sync failed for rahim@example.com'),
      exceptions: [SentryException(type: 'Api', value: 'token ${'b' * 64}')],
      request: SentryRequest(url: 'https://api/x?token=1'),
      breadcrumbs: [
        Breadcrumb(message: 'tap', data: {'title': 'Pay Karim 500'}),
      ],
    );
    final out = scrubEvent(event);
    expect(out.user!.id, 'u_123');
    expect(out.user!.email, isNull);
    expect(out.user!.name, isNull);
    expect(out.user!.ipAddress, isNull);
    expect(out.request, isNull);
    expect(out.message!.formatted, 'sync failed for [email]');
    expect(out.exceptions!.single.value, 'token [token]');
    expect(out.breadcrumbs!.single.data, isNull);
    expect(out.breadcrumbs!.single.message, 'tap');
  });

  test('no user stays no user', () {
    expect(scrubEvent(SentryEvent()).user, isNull);
  });

  test('privacy options', () {
    final o = SentryFlutterOptions();
    configureMonitoring(o, dsn: 'https://key@o0.ingest.sentry.io/0');
    expect(o.sendDefaultPii, isFalse);
    expect(o.sampleRate, 1.0);
    expect(o.tracesSampleRate, 0);
    expect(o.attachScreenshot, isFalse);
    expect(o.attachViewHierarchy, isFalse);
    expect(o.enableAutoSessionTracking, isFalse);
    expect(o.enableAutoNativeBreadcrumbs, isFalse);
    expect(o.beforeSend, isNotNull);
    expect(o.beforeBreadcrumb, isNotNull);
  });
}

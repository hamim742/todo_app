import 'package:app/config.dart';
import 'package:app/services/firebase_google.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('cancel detection', () {
    test('every "user backed out" code is silent', () {
      for (final c in [
        'canceled',
        'cancelled',
        'web-context-canceled',
        'web-context-cancelled',
        'popup-closed-by-user',
        'user-cancelled',
      ]) {
        expect(isGoogleCancelCode(c), isTrue, reason: c);
      }
    });
    test('real errors are not treated as cancels', () {
      for (final c in [
        'network-request-failed',
        'operation-not-allowed',
        'internal-error',
        '',
      ]) {
        expect(isGoogleCancelCode(c), isFalse, reason: c);
      }
    });
  });

  group('friendly errors', () {
    test('known codes map to actionable text', () {
      expect(
        friendlyGoogleError('network-request-failed'),
        contains('internet'),
      );
      expect(
        friendlyGoogleError('operation-not-allowed'),
        contains('not enabled'),
      );
      expect(friendlyGoogleError('user-disabled'), contains('disabled'));
      expect(friendlyGoogleError('too-many-requests'), contains('wait'));
      expect(
        friendlyGoogleError('account-exists-with-different-credential'),
        contains('password'),
      );
    });
    test('unknown codes keep the code for support and never throw', () {
      expect(friendlyGoogleError('something-new'), contains('something-new'));
    });
  });

  group('configuration', () {
    test('needs both an API key and a platform app id', () {
      expect(isFirebaseConfigured(apiKey: '', appId: '1:2:android:3'), isFalse);
      expect(isFirebaseConfigured(apiKey: 'AIza', appId: ''), isFalse);
      expect(
        isFirebaseConfigured(apiKey: 'AIza', appId: '1:2:android:3'),
        isTrue,
      );
    });
    test('empty values mean "not configured"; app ids are per platform', () {
      expect(isFirebaseConfigured(apiKey: '', appId: ''), isFalse);
      expect(firebaseAppIdFor(TargetPlatform.android), firebaseAndroidAppId);
      expect(firebaseAppIdFor(TargetPlatform.iOS), firebaseIosAppId);
      expect(firebaseAppIdFor(TargetPlatform.windows), '');
    });
    test('this project ships with its public Firebase client config as defaults (plain `flutter run` works)', () {
      expect(firebaseApiKey, startsWith('AIza'));
      expect(
        firebaseAndroidAppId,
        matches(RegExp(r'^1:\d+:android:[0-9a-f]+$')),
      );
      expect(firebaseMessagingSenderId, matches(RegExp(r'^\d+$')));
      expect(firebaseProjectId, 'todo-6a0f8');
    });
    test('FirebaseGoogleAuth without config reports GoogleNotConfigured and signOut is a safe no-op', () async {
      final g = FirebaseGoogleAuth(apiKeyOverride: '', appIdOverride: '');
      await expectLater(g.fetchIdToken(), throwsA(isA<GoogleNotConfigured>()));
      await g.signOut(); // must not touch Firebase (never initialised)
    });
  });
}

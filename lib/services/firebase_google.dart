import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import 'api_client.dart';
import '../l10n/lang.dart';

/// This build has no Firebase configuration (no --dart-define values) so Google sign-in can't start.
class GoogleNotConfigured implements Exception {}

/// The user closed the Google sign-in screen.
class GoogleCancelled implements Exception {}

/// Where the Google ID token comes from. The app uses [FirebaseGoogleAuth]; tests inject a fake.
abstract class GoogleIdTokenSource {
  /// Opens Google sign-in and returns a Firebase ID token for the backend to verify.
  /// Throws [GoogleNotConfigured], [GoogleCancelled] or [ApiException] (friendly message).
  Future<String> fetchIdToken();

  /// Forgets the client-side Firebase session (the backend session is ours, not Firebase's).
  Future<void> signOut();
}

/// Firebase Auth error codes that mean "the user backed out" — never worth an error message.
bool isGoogleCancelCode(String code) => const {
  'canceled',
  'cancelled',
  'web-context-canceled',
  'web-context-cancelled',
  'popup-closed-by-user',
  'user-cancelled',
}.contains(code);

/// Turns a Firebase Auth error code into something a person can act on.
String friendlyGoogleError(String code) {
  switch (code) {
    case 'network-request-failed':
      return tr(
        'No internet connection. Check your network and try again.',
        'ইন্টারনেট সংযোগ নেই। নেটওয়ার্ক দেখে আবার চেষ্টা করুন।',
      );
    case 'operation-not-allowed':
      return tr(
        'Google sign-in is not enabled for this project yet.',
        'Google সাইন-ইন এখনো চালু করা হয়নি।',
      );
    case 'user-disabled':
      return tr(
        'This account has been disabled.',
        'এই অ্যাকাউন্টটি বন্ধ করা হয়েছে।',
      );
    case 'too-many-requests':
      return tr(
        'Too many attempts. Please wait a moment and try again.',
        'অনেকবার চেষ্টা হয়েছে। একটু অপেক্ষা করে আবার চেষ্টা করুন।',
      );
    case 'account-exists-with-different-credential':
      return tr(
        'An account already exists with this email. Sign in with your password instead.',
        'এই ইমেইলে আগে থেকেই একটি অ্যাকাউন্ট আছে। পাসওয়ার্ড দিয়ে সাইন ইন করুন।',
      );
    default:
      return tr(
        'Google sign-in failed ($code). Please try again.',
        'Google সাইন-ইন হয়নি ($code)। আবার চেষ্টা করুন।',
      );
  }
}

/// A Firebase app id for [platform], or '' when none was provided (or the platform isn't supported).
String firebaseAppIdFor(TargetPlatform platform) {
  switch (platform) {
    case TargetPlatform.android:
      return firebaseAndroidAppId;
    case TargetPlatform.iOS:
      return firebaseIosAppId;
    default:
      return '';
  }
}

/// Google sign-in is only possible when the API key and this platform's app id were passed at build time.
bool isFirebaseConfigured({String? apiKey, String? appId}) =>
    (apiKey ?? firebaseApiKey).isNotEmpty && (appId ?? '').isNotEmpty;

/// Google sign-in through Firebase Authentication (browser-based provider flow: no SHA-1 / client-ID code needed).
/// Firebase is initialised lazily on the first tap from `--dart-define` values, so the app builds and runs with no config.
class FirebaseGoogleAuth implements GoogleIdTokenSource {
  FirebaseGoogleAuth({
    @visibleForTesting String? apiKeyOverride,
    @visibleForTesting this._appIdOverride,
  }) : _apiKey = apiKeyOverride ?? firebaseApiKey;

  final String _apiKey;
  final String? _appIdOverride;
  bool _touched = false;

  Future<void> _init() async {
    final appId = _appIdOverride ?? firebaseAppIdFor(defaultTargetPlatform);
    if (kIsWeb || !isFirebaseConfigured(apiKey: _apiKey, appId: appId)) {
      throw GoogleNotConfigured();
    }
    if (Firebase.apps.isNotEmpty) return;
    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: _apiKey,
          appId: appId,
          messagingSenderId: firebaseMessagingSenderId,
          projectId: firebaseProjectId,
          iosBundleId: firebaseIosBundleId.isEmpty ? null : firebaseIosBundleId,
        ),
      );
    } catch (e) {
      throw ApiException(
        'Could not start Google sign-in. Check the Firebase settings of this build.',
      );
    }
  }

  @override
  Future<String> fetchIdToken() async {
    await _init();
    _touched = true;
    try {
      final cred = await FirebaseAuth.instance.signInWithProvider(
        GoogleAuthProvider(),
      );
      final token = await cred.user?.getIdToken();
      if (token == null || token.isEmpty) {
        throw ApiException(
          "Google didn't return a sign-in token. Please try again.",
        );
      }
      return token;
    } on FirebaseAuthException catch (e) {
      if (isGoogleCancelCode(e.code)) throw GoogleCancelled();
      throw ApiException(friendlyGoogleError(e.code));
    }
  }

  @override
  Future<void> signOut() async {
    if (!_touched || Firebase.apps.isEmpty) return;
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }
}

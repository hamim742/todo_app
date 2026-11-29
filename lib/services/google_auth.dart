import 'package:google_sign_in/google_sign_in.dart';

import '../config.dart';
import 'api_client.dart';

class GoogleNotConfigured implements Exception {}

class GoogleCancelled implements Exception {}

bool _initialised = false;

/// Opens the Google account picker and returns an ID token for the backend to verify.
Future<String> fetchGoogleIdToken() async {
  if (googleServerClientId.isEmpty) throw GoogleNotConfigured();
  try {
    if (!_initialised) {
      await GoogleSignIn.instance.initialize(serverClientId: googleServerClientId);
      _initialised = true;
    }
    if (!GoogleSignIn.instance.supportsAuthenticate()) {
      throw ApiException('Google sign-in is not supported on this platform');
    }
    final account = await GoogleSignIn.instance.authenticate();
    final token = account.authentication.idToken;
    if (token == null) throw ApiException("Google didn't return an ID token — check the server client ID");
    return token;
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled) throw GoogleCancelled();
    throw ApiException(e.description ?? 'Google sign-in failed');
  }
}

Future<void> googleSignOut() async {
  if (!_initialised) return;
  try {
    await GoogleSignIn.instance.signOut();
  } catch (_) {}
}

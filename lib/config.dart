/// Backend base URL. Override at build/run time:
///   flutter run --dart-define=API_URL=http://192.168.0.10:5001/api/v1
/// Defaults: 10.0.2.2 is the host machine as seen from the Android emulator.
const String apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:5001/api/v1',
);

/// Web OAuth client ID that Google ID tokens are issued for (the backend's GOOGLE_CLIENT_IDS must contain it).
/// Pass with: --dart-define=GOOGLE_SERVER_CLIENT_ID=xxxx.apps.googleusercontent.com
const String googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

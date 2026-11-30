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

// ---------------------------------------------------------------------------------------------
// Store / legal configuration. Pass real values at build time, e.g.
//   flutter build appbundle --release \
//     --dart-define=API_URL=https://api.yourdomain.com/api/v1 \
//     --dart-define=LEGAL_BASE_URL=https://yourdomain.com \
//     --dart-define=SUPPORT_EMAIL=support@yourdomain.com \
//     --dart-define=PLAY_STORE_URL=https://play.google.com/store/apps/details?id=... \
//     --dart-define=APP_STORE_URL=https://apps.apple.com/app/id...
// The defaults below are placeholders and are NOT real addresses.
// ---------------------------------------------------------------------------------------------

/// Public website that hosts /privacy and /terms.
const String legalBaseUrl = String.fromEnvironment('LEGAL_BASE_URL', defaultValue: 'https://remindly.example.com');

/// Where support / feedback e-mails go.
const String supportEmail = String.fromEnvironment('SUPPORT_EMAIL', defaultValue: 'support@remindly.example.com');

/// Store listings (empty until the app is published).
const String playStoreUrl = String.fromEnvironment('PLAY_STORE_URL');
const String appStoreUrl = String.fromEnvironment('APP_STORE_URL');

/// Product name shown in the UI.
const String appName = 'Remindly';

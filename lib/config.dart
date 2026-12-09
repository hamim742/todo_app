/// Backend base URL. Override at build/run time:
///   flutter run --dart-define=API_URL=http://192.168.0.10:5001/api/v1
/// Defaults: 10.0.2.2 is the host machine as seen from the Android emulator.
const String apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:5001/api/v1',
);

/// Firebase (Google sign-in). Copy the values from the google-services.json of the Android app you register in
/// Firebase console -> Project settings -> Your apps. Without them the app still builds; Google sign-in just
/// explains how to set it up.
///
/// The defaults below are this project's PUBLIC Firebase client identifiers (the same values that ship inside
/// google-services.json in every Firebase Android app) — they are not secrets, and having them as defaults means
/// a plain `flutter run` / IDE Run button works. Use --dart-define to point the app at a different Firebase project.
///   --dart-define=FIREBASE_API_KEY=...            (client[0].api_key[0].current_key)
///   --dart-define=FIREBASE_ANDROID_APP_ID=...     (client[0].client_info.mobilesdk_app_id)
///   --dart-define=FIREBASE_MESSAGING_SENDER_ID=... (project_info.project_number)
///   --dart-define=FIREBASE_IOS_APP_ID=...         (only for iOS builds; from the iOS app's GoogleService-Info.plist)
///   --dart-define=FIREBASE_IOS_BUNDLE_ID=...      (optional, iOS)
///   --dart-define=FIREBASE_PROJECT_ID=...         (defaults to this project)
const String firebaseApiKey = String.fromEnvironment(
  'FIREBASE_API_KEY',
  defaultValue: 'AIzaSyDnO1yFaYrs8MWtdiyWpKN4laRkfFJBlwM',
);
const String firebaseProjectId = String.fromEnvironment(
  'FIREBASE_PROJECT_ID',
  defaultValue: 'todo-6a0f8',
);
const String firebaseMessagingSenderId = String.fromEnvironment(
  'FIREBASE_MESSAGING_SENDER_ID',
  defaultValue: '339278604248',
);
// TODO(launch): this id belongs to the old package (com.ghonta.app). Add an Android app "com.shomoymoto.app" in the
// Firebase console (with the debug, upload and Play signing SHA-1s) and put its app id here, or Google sign-in fails.
const String firebaseAndroidAppId = String.fromEnvironment(
  'FIREBASE_ANDROID_APP_ID',
  defaultValue: '1:339278604248:android:a302f5424521e655eef4ad',
);
const String firebaseIosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
const String firebaseIosBundleId = String.fromEnvironment(
  'FIREBASE_IOS_BUNDLE_ID',
);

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
const String legalBaseUrl = String.fromEnvironment(
  'LEGAL_BASE_URL',
  defaultValue: 'https://shomoymoto.example.com',
);

/// Where support / feedback e-mails go.
const String supportEmail = String.fromEnvironment(
  'SUPPORT_EMAIL',
  defaultValue: 'support@shomoymoto.example.com',
);

/// Store listings (empty until the app is published).
const String playStoreUrl = String.fromEnvironment('PLAY_STORE_URL');
const String appStoreUrl = String.fromEnvironment('APP_STORE_URL');

/// Product name shown in the UI.
const String appName = 'Shomoymoto';

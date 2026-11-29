/// Backend base URL. Override at build/run time:
///   flutter run --dart-define=API_URL=http://192.168.0.10:5000/api/v1
/// Defaults: 10.0.2.2 is the host machine as seen from the Android emulator.
const String apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:5000/api/v1',
);

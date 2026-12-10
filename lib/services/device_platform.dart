import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the "Alarm reliability" screen needs to know about the phone.
class DeviceInfo {
  const DeviceInfo({this.manufacturer = '', this.brand = '', this.model = ''});
  final String manufacturer, brand, model;

  factory DeviceInfo.fromMap(Map<Object?, Object?> m) => DeviceInfo(
    manufacturer: '${m['manufacturer'] ?? ''}',
    brand: '${m['brand'] ?? ''}',
    model: '${m['model'] ?? ''}',
  );
}

/// The few phone-level facts and shortcuts that Flutter doesn't expose: the brand, whether battery optimisation is off,
/// and deep links into the system settings pages. Android only; everywhere else the answers are "unknown" / false.
/// Tests replace [instance] with a fake.
abstract class DevicePlatform {
  static DevicePlatform instance = _AndroidDevicePlatform();

  /// Null when the platform can't say (iOS, web, tests).
  Future<DeviceInfo?> deviceInfo();

  /// True when the app is exempt from battery optimisation; null when unknown / not applicable.
  Future<bool?> batteryOptimizationIgnored();

  /// Each of these returns false when the phone has no such settings page.
  Future<bool> openBatterySettings();
  Future<bool> openAppNotificationSettings();
  Future<bool> openExactAlarmSettings();
  Future<bool> openAutostartSettings();
  Future<bool> openAppSettings();

  /// Android 14+: may this app show full-screen alarms? null where unknown (not Android).
  Future<bool?> canUseFullScreenIntent();

  /// Shows the app over the lock screen (and keeps the screen on) while an alarm is up; false hides it again.
  Future<void> showOverLockScreen(bool on);

  /// Sends the home-screen widgets their data (see services/home_widgets.dart).
  Future<void> updateWidgets(String json);

  /// What a home-screen widget tap asked for ('today', 'new_task', 'prayer'), once; null if nothing.
  Future<String?> takeWidgetAction();
}

class _AndroidDevicePlatform implements DevicePlatform {
  static const _channel = MethodChannel('com.shomoymoto.app/device');

  bool get _android => !kIsWeb && Platform.isAndroid;

  Future<T?> _call<T>(String method, [Object? args]) async {
    if (!_android) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> _open(String method) async =>
      (await _call<bool>(method)) == true;

  @override
  Future<DeviceInfo?> deviceInfo() async {
    final m = await _call<Map<Object?, Object?>>('deviceInfo');
    return m == null ? null : DeviceInfo.fromMap(m);
  }

  @override
  Future<bool?> batteryOptimizationIgnored() =>
      _call<bool>('isIgnoringBatteryOptimizations');

  @override
  Future<bool> openBatterySettings() => _open('openBatterySettings');

  @override
  Future<bool> openAppNotificationSettings() =>
      _open('openAppNotificationSettings');

  @override
  Future<bool> openExactAlarmSettings() => _open('openExactAlarmSettings');

  @override
  Future<bool> openAutostartSettings() => _open('openAutostartSettings');

  @override
  Future<bool> openAppSettings() => _open('openAppSettings');

  @override
  Future<bool?> canUseFullScreenIntent() =>
      _call<bool>('canUseFullScreenIntent');

  @override
  Future<void> showOverLockScreen(bool on) =>
      _call<bool>('showOverLockScreen', on);

  @override
  Future<void> updateWidgets(String json) => _call<bool>('updateWidgets', json);

  @override
  Future<String?> takeWidgetAction() => _call<String>('takeWidgetAction');
}

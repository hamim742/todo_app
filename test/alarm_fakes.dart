import 'package:app/services/alarm_test.dart';
import 'package:app/services/device_platform.dart';

/// A scriptable [DevicePlatform]: the test decides the brand, the battery state and which settings pages exist.
class FakeDevice implements DevicePlatform {
  FakeDevice({
    this.info = const DeviceInfo(
      manufacturer: 'TECNO',
      brand: 'TECNO',
      model: 'CK7n',
    ),
    this.battery,
  });

  DeviceInfo? info;
  bool? battery;
  bool hasAutostartPage = true;
  final opened = <String>[];

  @override
  Future<DeviceInfo?> deviceInfo() async => info;

  @override
  Future<bool?> batteryOptimizationIgnored() async => battery;

  Future<bool> _open(String what, [bool ok = true]) async {
    opened.add(what);
    return ok;
  }

  @override
  Future<bool> openBatterySettings() => _open('battery');
  @override
  Future<bool> openAppNotificationSettings() => _open('notifications');
  @override
  Future<bool> openExactAlarmSettings() => _open('exact');
  @override
  Future<bool> openAutostartSettings() => _open('autostart', hasAutostartPage);
  @override
  Future<bool> openAppSettings() => _open('app');

  bool? fullScreenAllowed = true;
  final lockScreenCalls = <bool>[];

  @override
  Future<bool?> canUseFullScreenIntent() async => fullScreenAllowed;

  @override
  Future<void> showOverLockScreen(bool on) async => lockScreenCalls.add(on);

  final widgetUpdates = <String>[];
  String? widgetAction;

  @override
  Future<void> updateWidgets(String json) async => widgetUpdates.add(json);

  @override
  Future<String?> takeWidgetAction() async {
    final a = widgetAction;
    widgetAction = null;
    return a;
  }
}

/// A fake notification backend for "Test my alarm": the test decides whether the alarm was seen.
class FakeAlarmBackend implements AlarmTestBackend {
  bool available = true;
  bool wasDelivered = false;
  final scheduled = <Duration>[];
  int cancels = 0;

  @override
  Future<DateTime?> schedule(Duration after) async {
    if (!available) return null;
    scheduled.add(after);
    return _clock?.call().add(after) ?? DateTime.now().add(after);
  }

  final DateTime Function()? _clock;
  FakeAlarmBackend([this._clock]);

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<bool> delivered() async => wasDelivered;
}

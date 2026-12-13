import 'package:flutter/foundation.dart';
import 'package:flutter_compass/flutter_compass.dart';

/// Where the phone's compass heading comes from. Injectable so tests use a fake.
abstract class HeadingSource {
  /// False when the device has no compass sensor (or this platform has none).
  bool get available;

  /// Magnetic heading in degrees clockwise from north (0-360); null = no usable reading right now.
  /// May end with an error if the sensor is missing.
  Stream<double?> get headings;
}

/// The real sensor, through `flutter_compass`. Android and iOS only.
class DeviceHeadingSource implements HeadingSource {
  @override
  bool get available {
    if (kIsWeb) return false;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    return FlutterCompass.events != null;
  }

  @override
  Stream<double?> get headings {
    final events = FlutterCompass.events;
    if (!available || events == null) return const Stream.empty();
    return events.map((e) => e.heading);
  }
}

/// Used by the Prayer screen's Qibla entry; tests replace it with a fake.
HeadingSource Function() headingSourceFactory = DeviceHeadingSource.new;

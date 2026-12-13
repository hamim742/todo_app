// Qibla direction: the initial great-circle bearing from a place to the Kaaba, computed offline.

import 'dart:math' as math;

const double kKaabaLat = 21.4225;
const double kKaabaLng = 39.8262;
const double _earthKm = 6371.0;

double _rad(double d) => d * math.pi / 180;

/// Initial bearing (degrees clockwise from true north, 0 <= result < 360) from (lat, lng) to the Kaaba.
/// At the Kaaba itself the direction is undefined; 0 is returned.
double qiblaBearing(double lat, double lng) {
  final p1 = _rad(lat), p2 = _rad(kKaabaLat);
  final dl = _rad(kKaabaLng - lng);
  final y = math.sin(dl) * math.cos(p2);
  final x =
      math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl);
  if (y.abs() < 1e-12 && x.abs() < 1e-12) return 0;
  final deg = math.atan2(y, x) * 180 / math.pi;
  final r = (deg + 360) % 360;
  return r >= 360 ? 0 : r;
}

/// Great-circle (haversine) distance to the Kaaba in kilometres.
double qiblaDistanceKm(double lat, double lng) {
  final p1 = _rad(lat), p2 = _rad(kKaabaLat);
  final dp = p2 - p1, dl = _rad(kKaabaLng - lng);
  final a =
      math.pow(math.sin(dp / 2), 2) +
      math.cos(p1) * math.cos(p2) * math.pow(math.sin(dl / 2), 2);
  return 2 * _earthKm * math.asin(math.sqrt(a.clamp(0.0, 1.0).toDouble()));
}

/// Shortest signed difference a - b in degrees, in (-180, 180].
double angleDiff(double a, double b) {
  var d = (a - b) % 360;
  if (d > 180) d -= 360;
  if (d <= -180) d += 360;
  return d;
}

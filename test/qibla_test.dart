import 'package:app/utils/qibla.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Dhaka bearing is about 277.6 and distance about 5,170 km', () {
    expect(qiblaBearing(23.8103, 90.4125), closeTo(277.6, 0.5));
    final km = qiblaDistanceKm(23.8103, 90.4125);
    expect(km, inInclusiveRange(5100, 5250));
  });

  test('the Kaaba itself: zero distance, bearing defined', () {
    expect(qiblaDistanceKm(kKaabaLat, kKaabaLng), closeTo(0, 0.001));
    final b = qiblaBearing(kKaabaLat, kKaabaLng);
    expect(b, inInclusiveRange(0, 360));
  });

  test('cardinal sanity and range', () {
    expect(qiblaBearing(kKaabaLat - 10, kKaabaLng), closeTo(0, 0.001));
    expect(qiblaBearing(kKaabaLat + 10, kKaabaLng), closeTo(180, 0.001));
    expect(qiblaBearing(40.7128, -74.006), closeTo(58.5, 1)); // New York
    for (final lat in [-90.0, -45.0, 0.0, 60.0, 90.0]) {
      for (final lng in [-180.0, -90.0, 0.0, 90.0, 180.0]) {
        final b = qiblaBearing(lat, lng);
        expect(b >= 0 && b < 360, isTrue, reason: '$lat,$lng -> $b');
      }
    }
  });

  test('angleDiff takes the short way round', () {
    expect(angleDiff(10, 350), closeTo(20, 1e-9));
    expect(angleDiff(350, 10), closeTo(-20, 1e-9));
    expect(angleDiff(0, 180), closeTo(180, 1e-9));
    expect(angleDiff(180, 0), closeTo(180, 1e-9));
    expect(angleDiff(721, 1), closeTo(0, 1e-9));
    expect(angleDiff(90, 90), 0);
  });
}

// Offline Sehri / Iftar times for the 64 districts of Bangladesh.
//
// Method (matches the Islamic Foundation Bangladesh timetable to the minute on the 2026 Dhaka samples in
// test/ramadan_test.dart):
//  • Sehri ends at Subh Sadiq = sun 18° below the horizon, rounded DOWN after a half-minute margin;
//  • Iftar = sunset (upper limb + refraction, 0.833°) plus 1.5 minutes, rounded UP.
// Rounding always errs on the side of caution: Sehri a little earlier, Iftar a little later.
// Times are computed for Bangladesh Standard Time (UTC+6) and returned as real instants (DateTime in UTC → local).

import 'dart:math' as math;

class District {
  const District(this.id, this.en, this.bn, this.lat, this.lng);
  final String id, en, bn;
  final double lat, lng;
}

/// District headquarters (division order, then alphabetical-ish). Ids are stable keys stored in settings.
const kDistricts = <District>[
  // ঢাকা বিভাগ
  District('dhaka', 'Dhaka', 'ঢাকা', 23.8103, 90.4125),
  District('gazipur', 'Gazipur', 'গাজীপুর', 23.9999, 90.4203),
  District('narayanganj', 'Narayanganj', 'নারায়ণগঞ্জ', 23.6238, 90.5000),
  District('narsingdi', 'Narsingdi', 'নরসিংদী', 23.9322, 90.7151),
  District('manikganj', 'Manikganj', 'মানিকগঞ্জ', 23.8617, 90.0003),
  District('munshiganj', 'Munshiganj', 'মুন্সিগঞ্জ', 23.5422, 90.5305),
  District('tangail', 'Tangail', 'টাঙ্গাইল', 24.2513, 89.9167),
  District('kishoreganj', 'Kishoreganj', 'কিশোরগঞ্জ', 24.4449, 90.7766),
  District('faridpur', 'Faridpur', 'ফরিদপুর', 23.6071, 89.8429),
  District('gopalganj', 'Gopalganj', 'গোপালগঞ্জ', 23.0050, 89.8266),
  District('madaripur', 'Madaripur', 'মাদারীপুর', 23.1641, 90.1897),
  District('rajbari', 'Rajbari', 'রাজবাড়ী', 23.7574, 89.6444),
  District('shariatpur', 'Shariatpur', 'শরীয়তপুর', 23.2423, 90.4348),
  // ময়মনসিংহ বিভাগ
  District('mymensingh', 'Mymensingh', 'ময়মনসিংহ', 24.7471, 90.4203),
  District('jamalpur', 'Jamalpur', 'জামালপুর', 24.9375, 89.9378),
  District('netrokona', 'Netrokona', 'নেত্রকোণা', 24.8709, 90.7279),
  District('sherpur', 'Sherpur', 'শেরপুর', 25.0205, 90.0153),
  // চট্টগ্রাম বিভাগ
  District('chattogram', 'Chattogram', 'চট্টগ্রাম', 22.3569, 91.7832),
  District('coxsbazar', "Cox's Bazar", 'কক্সবাজার', 21.4272, 92.0058),
  District('cumilla', 'Cumilla', 'কুমিল্লা', 23.4607, 91.1809),
  District('feni', 'Feni', 'ফেনী', 23.0159, 91.3976),
  District('noakhali', 'Noakhali', 'নোয়াখালী', 22.8696, 91.0995),
  District('lakshmipur', 'Lakshmipur', 'লক্ষ্মীপুর', 22.9447, 90.8282),
  District('chandpur', 'Chandpur', 'চাঁদপুর', 23.2333, 90.6713),
  District(
    'brahmanbaria',
    'Brahmanbaria',
    'ব্রাহ্মণবাড়িয়া',
    23.9571,
    91.1119,
  ),
  District('rangamati', 'Rangamati', 'রাঙ্গামাটি', 22.6533, 92.1750),
  District('khagrachhari', 'Khagrachhari', 'খাগড়াছড়ি', 23.1193, 91.9847),
  District('bandarban', 'Bandarban', 'বান্দরবান', 22.1953, 92.2184),
  // সিলেট বিভাগ
  District('sylhet', 'Sylhet', 'সিলেট', 24.8949, 91.8687),
  District('moulvibazar', 'Moulvibazar', 'মৌলভীবাজার', 24.4829, 91.7774),
  District('habiganj', 'Habiganj', 'হবিগঞ্জ', 24.3745, 91.4155),
  District('sunamganj', 'Sunamganj', 'সুনামগঞ্জ', 25.0658, 91.3950),
  // রাজশাহী বিভাগ
  District('rajshahi', 'Rajshahi', 'রাজশাহী', 24.3745, 88.6042),
  District('bogura', 'Bogura', 'বগুড়া', 24.8466, 89.3773),
  District('pabna', 'Pabna', 'পাবনা', 24.0064, 89.2372),
  District('sirajganj', 'Sirajganj', 'সিরাজগঞ্জ', 24.4534, 89.7007),
  District('natore', 'Natore', 'নাটোর', 24.4206, 89.0003),
  District('naogaon', 'Naogaon', 'নওগাঁ', 24.7936, 88.9318),
  District(
    'chapainawabganj',
    'Chapainawabganj',
    'চাঁপাইনবাবগঞ্জ',
    24.5965,
    88.2776,
  ),
  District('joypurhat', 'Joypurhat', 'জয়পুরহাট', 25.0968, 89.0227),
  // রংপুর বিভাগ
  District('rangpur', 'Rangpur', 'রংপুর', 25.7439, 89.2752),
  District('dinajpur', 'Dinajpur', 'দিনাজপুর', 25.6217, 88.6355),
  District('thakurgaon', 'Thakurgaon', 'ঠাকুরগাঁও', 26.0336, 88.4616),
  District('panchagarh', 'Panchagarh', 'পঞ্চগড়', 26.3411, 88.5541),
  District('nilphamari', 'Nilphamari', 'নীলফামারী', 25.9310, 88.8560),
  District('lalmonirhat', 'Lalmonirhat', 'লালমনিরহাট', 25.9923, 89.2847),
  District('kurigram', 'Kurigram', 'কুড়িগ্রাম', 25.8072, 89.6295),
  District('gaibandha', 'Gaibandha', 'গাইবান্ধা', 25.3297, 89.5430),
  // খুলনা বিভাগ
  District('khulna', 'Khulna', 'খুলনা', 22.8456, 89.5403),
  District('jashore', 'Jashore', 'যশোর', 23.1664, 89.2081),
  District('satkhira', 'Satkhira', 'সাতক্ষীরা', 22.7185, 89.0705),
  District('bagerhat', 'Bagerhat', 'বাগেরহাট', 22.6516, 89.7859),
  District('narail', 'Narail', 'নড়াইল', 23.1725, 89.5127),
  District('magura', 'Magura', 'মাগুরা', 23.4873, 89.4199),
  District('jhenaidah', 'Jhenaidah', 'ঝিনাইদহ', 23.5450, 89.1726),
  District('chuadanga', 'Chuadanga', 'চুয়াডাঙ্গা', 23.6402, 88.8418),
  District('kushtia', 'Kushtia', 'কুষ্টিয়া', 23.9013, 89.1205),
  District('meherpur', 'Meherpur', 'মেহেরপুর', 23.7622, 88.6318),
  // বরিশাল বিভাগ
  District('barishal', 'Barishal', 'বরিশাল', 22.7010, 90.3535),
  District('patuakhali', 'Patuakhali', 'পটুয়াখালী', 22.3596, 90.3299),
  District('bhola', 'Bhola', 'ভোলা', 22.6859, 90.6482),
  District('pirojpur', 'Pirojpur', 'পিরোজপুর', 22.5841, 89.9720),
  District('jhalokathi', 'Jhalokathi', 'ঝালকাঠি', 22.6406, 90.1987),
  District('barguna', 'Barguna', 'বরগুনা', 22.0953, 90.1121),
];

const kDefaultDistrictId = 'dhaka';

District districtById(String? id) =>
    kDistricts.firstWhere((d) => d.id == id, orElse: () => kDistricts.first);

/// Sehri end and Iftar for one fasting day.
class FastTimes {
  const FastTimes(this.sehri, this.iftar);

  /// Last moment to eat (Subh Sadiq, rounded down).
  final DateTime sehri;

  /// Iftar (Maghrib, rounded up).
  final DateTime iftar;
}

const _bstOffsetHours = 6.0;

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;

double _julian(int y, int m, int d) {
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = y ~/ 100;
  final b = 2 - a + a ~/ 4;
  return (365.25 * (y + 4716)).floorToDouble() +
      (30.6001 * (m + 1)).floorToDouble() +
      d +
      b -
      1524.5;
}

/// Declination and equation of time (hours) for a Julian day.
({double dec, double eqt}) _sun(double jd) {
  final d = jd - 2451545.0;
  final g = (357.529 + 0.98560028 * d) % 360;
  final q = (280.459 + 0.98564736 * d) % 360;
  final l =
      (q + 1.915 * math.sin(_rad(g)) + 0.020 * math.sin(_rad(2 * g))) % 360;
  final e = 23.439 - 0.00000036 * d;
  var ra =
      _deg(
        math.atan2(math.cos(_rad(e)) * math.sin(_rad(l)), math.cos(_rad(l))),
      ) /
      15;
  ra = ra % 24;
  final dec = _deg(math.asin(math.sin(_rad(e)) * math.sin(_rad(l))));
  var eqt = q / 15 - ra;
  eqt = (eqt + 12) % 24 - 12;
  return (dec: dec, eqt: eqt);
}

/// Hours (UT-based day fraction, before longitude/timezone correction) when the sun is [angle]° below the horizon.
double _sunAngleTime(
  double jd,
  double lat,
  double angle,
  double guess,
  bool beforeNoon,
) {
  var t = guess;
  for (var i = 0; i < 2; i++) {
    final s = _sun(jd + t / 24);
    final noon = 12 - s.eqt;
    final cosH =
        (-math.sin(_rad(angle)) - math.sin(_rad(s.dec)) * math.sin(_rad(lat))) /
        (math.cos(_rad(s.dec)) * math.cos(_rad(lat)));
    final h = _deg(math.acos(cosH.clamp(-1.0, 1.0))) / 15;
    t = beforeNoon ? noon - h : noon + h;
  }
  return t;
}

/// Sehri end and Iftar on the calendar day [day] (its year/month/day are read as a Bangladesh date).
FastTimes fastTimes(DateTime day, District at) {
  final jd = _julian(day.year, day.month, day.day) - at.lng / (15 * 24);
  final fajr = _sunAngleTime(jd, at.lat, 18, 5, true);
  final sunset = _sunAngleTime(jd, at.lat, 0.833, 18, false);
  double local(double h) =>
      (h + _bstOffsetHours - at.lng / 15) * 60; // minutes after BST midnight
  final sehriMin = (local(fajr) - 0.5).floor();
  final iftarMin = (local(sunset) + 1.5).ceil();
  final midnightUtc = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).subtract(const Duration(hours: 6));
  return FastTimes(
    midnightUtc.add(Duration(minutes: sehriMin)).toLocal(),
    midnightUtc.add(Duration(minutes: iftarMin)).toLocal(),
  );
}

// ------------------------------------------------------------------ the five daily prayers

enum Prayer { fajr, dhuhr, asr, maghrib, isha }

/// Start of each prayer on one day (Hanafi Asr, Fajr/Isha at 18°), the way the Islamic Foundation Bangladesh
/// publishes them: the computed moment plus a one-minute margin, rounded up (Dhuhr: to the nearest minute; checked against its Dhaka list for
/// 3 Dec 2026 in test/prayer_anchor_test.dart).
class PrayerTimes {
  const PrayerTimes(this._starts, this.sunrise);
  final Map<Prayer, DateTime> _starts;

  /// End of Fajr.
  final DateTime sunrise;

  DateTime operator [](Prayer p) => _starts[p]!;
}

PrayerTimes prayerTimes(DateTime day, District at) {
  final jd = _julian(day.year, day.month, day.day) - at.lng / (15 * 24);
  double local(double h) => (h + _bstOffsetHours - at.lng / 15) * 60;
  final noon = 12 - _sun(jd + 0.5).eqt;
  // Hanafi Asr: an object's shadow is twice its length plus the noon shadow
  var asr = 15.0;
  for (var i = 0; i < 2; i++) {
    final dec = _sun(jd + asr / 24).dec;
    final altitude = _deg(
      math.atan(1 / (2 + math.tan(_rad((at.lat - dec).abs())))),
    );
    asr = _sunAngleTime(jd, at.lat, -altitude, asr, false);
  }
  final raw = <Prayer, double>{
    Prayer.fajr: _sunAngleTime(jd, at.lat, 18, 5, true),
    Prayer.dhuhr: noon,
    Prayer.asr: asr,
    Prayer.maghrib: _sunAngleTime(jd, at.lat, 0.833, 18, false),
    Prayer.isha: _sunAngleTime(jd, at.lat, 18, 19, false),
  };
  final midnightUtc = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).subtract(const Duration(hours: 6));
  DateTime at0(double minutes) =>
      midnightUtc.add(Duration(minutes: minutes.ceil())).toLocal();
  return PrayerTimes(
    {
      for (final e in raw.entries)
        // Dhuhr is "zawal + 1 minute" to the nearest minute; the others are rounded up
        e.key: e.key == Prayer.dhuhr
            ? midnightUtc
                  .add(Duration(minutes: (local(e.value) + 1).round()))
                  .toLocal()
            : at0(local(e.value) + 1),
    },
    midnightUtc
        .add(
          Duration(
            minutes: local(_sunAngleTime(jd, at.lat, 0.833, 6, true)).floor(),
          ),
        )
        .toLocal(),
  );
}

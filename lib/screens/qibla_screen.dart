import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart' show appState;
import '../services/heading_source.dart';
import '../theme.dart';
import '../utils/prayer_times.dart';
import '../utils/qibla.dart';
import '../widgets/islamic_icons.dart';

void openQibla(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const QiblaScreen()));

/// Within this many degrees of the Qibla the dial counts as "aligned" (and leaves again past [kLeaveDeg]).
const double kAlignDeg = 3;
const double kLeaveDeg = 5;

/// Low-pass weight for each new compass sample (smaller = smoother, slower).
const double kHeadingSmoothing = 0.3;

/// "১২৩.৪°"; 359.96° rounds to "০°", not "৩৬০.০°".
String qiblaDegLabel(double v) {
  var r = (v * 10).round() / 10;
  r %= 360;
  if (r < 0) r += 360;
  return n(r == 0 ? '0°' : '${r.toStringAsFixed(1)}°');
}

String _deg(double v) => qiblaDegLabel(v);

String _km(double v) {
  final s = v.round().toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return n(out.toString());
}

class QiblaScreen extends StatefulWidget {
  const QiblaScreen({super.key, this.source, this.district});

  /// Defaults to [headingSourceFactory]; tests pass a fake.
  final HeadingSource? source;

  /// Defaults to the app's chosen district.
  final District? district;

  @override
  State<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends State<QiblaScreen> {
  late final HeadingSource _source = widget.source ?? headingSourceFactory();
  StreamSubscription<double?>? _sub;
  bool _failed = false;

  /// Smoothed heading, unwrapped (it can pass 360 / go below 0) so the dial never spins the long way round.
  double? _heading;
  bool _aligned = false;

  District get _district => widget.district ?? appState.ramadanDistrict;

  @override
  void initState() {
    super.initState();
    if (_source.available) {
      _sub = _source.headings.listen(
        _onHeading,
        onError: (_) {
          if (mounted) setState(() => _failed = true);
        },
      );
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _onHeading(double? raw) {
    if (!mounted || raw == null || raw.isNaN) return;
    final q = qiblaBearing(_district.lat, _district.lng);
    setState(() {
      final cur = _heading;
      _heading = cur == null
          ? raw
          : cur + kHeadingSmoothing * angleDiff(raw, cur);
      final off = angleDiff(q, _heading!).abs();
      final was = _aligned;
      _aligned = was ? off <= kLeaveDeg : off <= kAlignDeg;
      if (_aligned && !was) HapticFeedback.lightImpact();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final d = _district;
    final q = qiblaBearing(d.lat, d.lng);
    final km = qiblaDistanceKm(d.lat, d.lng);
    final live = _source.available && !_failed;
    final h = live ? _heading : null;
    final eastward = q <= 180;
    final side = eastward ? tr('east', 'পূর্ব') : tr('west', 'পশ্চিম');
    final accent = _aligned ? AppColors.done(b) : scheme.onSurfaceVariant;

    final String status;
    if (!live) {
      status = tr(
        'No compass sensor on this phone — turn ${_deg(q)} from north towards $side',
        'এই ফোনে কম্পাস সেন্সর নেই — উত্তর থেকে ${_deg(q)} ঘুরে দাঁড়ান',
      );
    } else if (h == null) {
      status = tr('Waiting for the compass…', 'কম্পাসের জন্য অপেক্ষা করছি…');
    } else if (_aligned) {
      status = tr('You are facing the Qibla ✓', 'আপনি কিবলার দিকে আছেন ✓');
    } else {
      final off = angleDiff(q, h);
      status = off > 0
          ? tr('Turn right ${_deg(off.abs())}', 'ডানে ${_deg(off.abs())} ঘুরুন')
          : tr('Turn left ${_deg(off.abs())}', 'বামে ${_deg(off.abs())} ঘুরুন');
    }

    return Scaffold(
      appBar: AppBar(
        title: IslamicTitle(
          IslamicGlyph.qibla,
          tr('Qibla', 'কিবলা'),
          color: AppColors.today(Theme.of(context).brightness),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final dial = math.min(c.maxWidth - 40, 320.0).clamp(200.0, 320.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              child: Column(
                children: [
                  Semantics(
                    label: h == null
                        ? tr('Qibla dial, fixed', 'কিবলা ডায়াল, স্থির')
                        : tr(
                            'Qibla dial, heading ${_deg(h % 360)}',
                            'কিবলা ডায়াল, দিক ${_deg(h % 360)}',
                          ),
                    child: SizedBox(
                      key: const ValueKey('qibla-dial'),
                      width: dial,
                      height: dial,
                      child: CustomPaint(
                        painter: _DialPainter(
                          rotationDeg: h == null ? 0 : -h,
                          qibla: q,
                          aligned: _aligned,
                          ring: _aligned ? AppColors.done(b) : AppColors.sky,
                          ink: scheme.onSurface,
                          faint: scheme.outlineVariant,
                          north: AppColors.danger(b),
                          kaaba: AppColors.navy,
                          kaabaTrim: AppColors.amber,
                          staticArrow: h == null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    key: const ValueKey('qibla-status'),
                    status,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                      color: _aligned ? accent : scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    key: const ValueKey('qibla-degrees'),
                    tr(
                      'Qibla ${_deg(q)} · from north towards $side',
                      'কিবলা ${_deg(q)} · উত্তর থেকে $side দিকে',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, height: 1.4),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    key: const ValueKey('qibla-distance'),
                    tr(
                      '${d.en} to Makkah: ${_km(km)} km',
                      '${d.bn} থেকে মক্কা: ${_km(km)} কিমি',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  _Note(
                    icon: Icons.all_inclusive_rounded,
                    text: tr(
                      'Calibrate: move the phone in a figure 8.',
                      'ফোন ৮-এর মতো ঘুরিয়ে ক্যালিব্রেট করুন।',
                    ),
                  ),
                  _Note(
                    icon: Icons.sensors_off_outlined,
                    text: tr(
                      'Keep away from metal, magnets and speakers.',
                      'ধাতু, চুম্বক ও স্পিকার থেকে দূরে রাখুন।',
                    ),
                  ),
                  _Note(
                    icon: Icons.info_outline_rounded,
                    text: tr(
                      'Magnetic compass: may be off by a few degrees (it is not corrected to true north).',
                      'চুম্বকীয় কম্পাস: কয়েক ডিগ্রি ভুল হতে পারে (সত্য উত্তরে সংশোধন করা নেই)।',
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: c),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13.5, height: 1.4, color: c),
            ),
          ),
        ],
      ),
    );
  }
}

/// The dial: ticks and N/E/S/W turn with [rotationDeg]; the Kaaba marker sits at the Qibla bearing on the rim;
/// a fixed triangle at the top is where the phone points. Without a sensor the dial stays put (N up) and an arrow
/// shows the bearing from north.
class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.rotationDeg,
    required this.qibla,
    required this.aligned,
    required this.ring,
    required this.ink,
    required this.faint,
    required this.north,
    required this.kaaba,
    required this.kaabaTrim,
    required this.staticArrow,
  });

  final double rotationDeg, qibla;
  final bool aligned, staticArrow;
  final Color ring, ink, faint, north, kaaba, kaabaTrim;

  double _r(double deg) => deg * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 18;

    // fixed top marker
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy - r - 1)
        ..lineTo(c.dx - 9, c.dy - r - 15)
        ..lineTo(c.dx + 9, c.dy - r - 15)
        ..close(),
      Paint()..color = ring,
    );

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(_r(rotationDeg));

    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = aligned ? 6 : 4
        ..color = ring,
    );
    canvas.drawCircle(
      Offset.zero,
      r - 3,
      Paint()..color = ring.withValues(alpha: aligned ? 0.16 : 0.08),
    );

    for (var a = 0; a < 360; a += 10) {
      final major = a % 90 == 0;
      final len = major ? 14.0 : (a % 30 == 0 ? 10.0 : 6.0);
      canvas.save();
      canvas.rotate(_r(a.toDouble()));
      canvas.drawLine(
        Offset(0, -r + 4),
        Offset(0, -r + 4 + len),
        Paint()
          ..strokeWidth = major ? 2.5 : 1.5
          ..color = a == 0 ? north : faint,
      );
      canvas.restore();
    }

    void letter(String t, double deg, Color col) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(
            color: col,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.rotate(_r(deg));
      canvas.translate(0, -r + 34);
      canvas.rotate(
        -_r(deg + rotationDeg),
      ); // keep the letter upright on screen
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }

    letter('N', 0, north);
    letter('E', 90, ink);
    letter('S', 180, ink);
    letter('W', 270, ink);

    // Qibla direction: a line from the centre and the Kaaba on the rim
    canvas.save();
    canvas.rotate(_r(qibla));
    canvas.drawLine(
      Offset.zero,
      Offset(0, -r + 62),
      Paint()
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = ring,
    );
    if (staticArrow) {
      canvas.drawPath(
        Path()
          ..moveTo(0, -r + 38)
          ..lineTo(-11, -r + 62)
          ..lineTo(11, -r + 62)
          ..close(),
        Paint()..color = ring,
      );
    }
    final box = Rect.fromCenter(
      center: Offset(0, -r + 62),
      width: 26,
      height: 26,
    );
    if (!staticArrow) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(4)),
        Paint()..color = kaaba,
      );
      canvas.drawRect(
        Rect.fromLTWH(box.left, box.top + 6, box.width, 4),
        Paint()..color = kaabaTrim,
      );
    }
    canvas.restore();

    canvas.drawCircle(Offset.zero, 7, Paint()..color = ring);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialPainter o) =>
      o.rotationDeg != rotationDeg ||
      o.qibla != qibla ||
      o.aligned != aligned ||
      o.ring != ring ||
      o.staticArrow != staticArrow;
}

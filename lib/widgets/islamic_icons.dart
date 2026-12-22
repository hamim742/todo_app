// Islamic-themed glyphs for the Ibadat section, drawn with paths in a 24×24 box (no SVG package). They take one
// colour like an Icon, so they sit in the same tiles and rows. The web draws the very same path data
// (frontend/src/components/ibadat/IslamicIcons.tsx); keep the two in step — test/islamic_icons_test.dart checks it.

import 'package:material_ui/material_ui.dart';

enum IslamicGlyph {
  /// Crescent moon with a star.
  kalima,

  /// Two raised open palms (dua).
  salahDua,

  /// Raised palms with a small star above.
  daily,

  /// Open Quran on a rehal (X-shaped book stand).
  surah,

  /// Prayer mat with a mihrab arch.
  rules,

  /// Ring of prayer beads with a tassel.
  tasbih,

  /// Compass whose needle points up-right at a small Kaaba (solid cube with its band) outside the ring.
  qibla,

  /// Outline star.
  favourites,

  /// Half sun on the horizon with a small crescent (morning & evening adhkar).
  morningEvening,

  /// Eight-point star (rub el hizb) outline with a dot in the middle (the 99 names of Allah).
  names99,
}

/// One stroke or fill. [stroke] is the line width in the 24-unit box (0 = no outline).
class _El {
  const _El.path(this.d, {this.fill = false, this.stroke = 2})
    : cx = 0,
      cy = 0,
      r = 0;
  const _El.circle(
    this.cx,
    this.cy,
    this.r, {
    this.fill = false,
    this.stroke = 2,
  }) : d = null;
  final String? d;
  final double cx, cy, r;
  final bool fill;
  final double stroke;
}

/// The path data, shared one-for-one with the web.
const Map<IslamicGlyph, List<_El>> _glyphs = {
  IslamicGlyph.kalima: [
    _El.path('M10.98 4.51A8.5 8.5 0 1 0 18.52 15.82A6.8 6.8 0 0 1 10.98 4.51Z'),
    _El.path(
      'M17.6 4L18.45 6.43L21.02 6.49L18.98 8.05L19.72 10.51L17.6 9.05L15.48 10.51L16.22 8.05L14.18 6.49L16.75 6.43Z',
      fill: true,
      stroke: 0.8,
    ),
  ],
  IslamicGlyph.salahDua: [
    _El.path(
      'M11.09 21.04L10.11 9.83A0.75 0.75 0 0 0 8.61 9.96L8.45 8.07A0.75 0.75 0 0 0 6.95 8.2L6.89 7.5A0.75 0.75 0 0 0 5.4 7.63L5.49 8.73A0.75 0.75 0 0 0 4 8.86L4.62 15.98L2.36 11.86A0.85 0.85 0 0 0 1.05 12.98L3.54 18.49L5.11 21.56Z',
      stroke: 1.5,
    ),
    _El.path('M8.61 9.96L8.93 13.55', stroke: 1.1),
    _El.path('M6.95 8.2L7.27 11.79', stroke: 1.1),
    _El.path('M5.49 8.73L5.81 12.32', stroke: 1.1),
    _El.path(
      'M12.91 21.04L13.89 9.83A0.75 0.75 0 0 1 15.39 9.96L15.55 8.07A0.75 0.75 0 0 1 17.05 8.2L17.11 7.5A0.75 0.75 0 0 1 18.6 7.63L18.51 8.73A0.75 0.75 0 0 1 20 8.86L19.38 15.98L21.64 11.86A0.85 0.85 0 0 1 22.95 12.98L20.46 18.49L18.89 21.56Z',
      stroke: 1.5,
    ),
    _El.path('M15.39 9.96L15.07 13.55', stroke: 1.1),
    _El.path('M17.05 8.2L16.73 11.79', stroke: 1.1),
    _El.path('M18.51 8.73L18.19 12.32', stroke: 1.1),
  ],
  IslamicGlyph.daily: [
    _El.path(
      'M11.09 21.04L10.11 9.83A0.75 0.75 0 0 0 8.61 9.96L8.45 8.07A0.75 0.75 0 0 0 6.95 8.2L6.89 7.5A0.75 0.75 0 0 0 5.4 7.63L5.49 8.73A0.75 0.75 0 0 0 4 8.86L4.62 15.98L2.36 11.86A0.85 0.85 0 0 0 1.05 12.98L3.54 18.49L5.11 21.56Z',
      stroke: 1.5,
    ),
    _El.path('M8.61 9.96L8.93 13.55', stroke: 1.1),
    _El.path('M6.95 8.2L7.27 11.79', stroke: 1.1),
    _El.path('M5.49 8.73L5.81 12.32', stroke: 1.1),
    _El.path(
      'M12.91 21.04L13.89 9.83A0.75 0.75 0 0 1 15.39 9.96L15.55 8.07A0.75 0.75 0 0 1 17.05 8.2L17.11 7.5A0.75 0.75 0 0 1 18.6 7.63L18.51 8.73A0.75 0.75 0 0 1 20 8.86L19.38 15.98L21.64 11.86A0.85 0.85 0 0 1 22.95 12.98L20.46 18.49L18.89 21.56Z',
      stroke: 1.5,
    ),
    _El.path('M15.39 9.96L15.07 13.55', stroke: 1.1),
    _El.path('M17.05 8.2L16.73 11.79', stroke: 1.1),
    _El.path('M18.51 8.73L18.19 12.32', stroke: 1.1),
    _El.path(
      'M12 0.4L12.68 2.37L14.76 2.4L13.09 3.66L13.7 5.65L12 4.45L10.3 5.65L10.91 3.66L9.24 2.4L11.32 2.37Z',
      fill: true,
      stroke: 0.6,
    ),
  ],
  IslamicGlyph.surah: [
    _El.path(
      'M12 11.5C9.6 9.7 6.6 8.9 3 9.2V4.4C6.6 4.1 9.6 4.9 12 6.7C14.4 4.9 17.4 4.1 21 4.4V9.2C17.4 8.9 14.4 9.7 12 11.5Z',
    ),
    _El.path('M12 6.7V11.5'),
    _El.path('M4.5 12.5L15 21.5'),
    _El.path('M19.5 12.5L9 21.5'),
  ],
  IslamicGlyph.rules: [
    _El.path(
      'M7 2.5H17A2 2 0 0 1 19 4.5V17.5A2 2 0 0 1 17 19.5H7A2 2 0 0 1 5 17.5V4.5A2 2 0 0 1 7 2.5Z',
    ),
    _El.path('M9 16V10.6Q9 8.2 12 6.2Q15 8.2 15 10.6V16Z'),
    _El.path('M8 19.5V22M12 19.5V22M16 19.5V22', stroke: 1.6),
  ],
  IslamicGlyph.tasbih: [
    _El.circle(8.7, 15.02, 1.35, fill: true, stroke: 0),
    _El.circle(6.28, 12.6, 1.35, fill: true, stroke: 0),
    _El.circle(5.4, 9.3, 1.35, fill: true, stroke: 0),
    _El.circle(6.28, 6, 1.35, fill: true, stroke: 0),
    _El.circle(8.7, 3.58, 1.35, fill: true, stroke: 0),
    _El.circle(12, 2.7, 1.35, fill: true, stroke: 0),
    _El.circle(15.3, 3.58, 1.35, fill: true, stroke: 0),
    _El.circle(17.72, 6, 1.35, fill: true, stroke: 0),
    _El.circle(18.6, 9.3, 1.35, fill: true, stroke: 0),
    _El.circle(17.72, 12.6, 1.35, fill: true, stroke: 0),
    _El.circle(15.3, 15.02, 1.35, fill: true, stroke: 0),
    _El.circle(12, 16.2, 1.75, fill: true, stroke: 0),
    _El.path('M12 17.9V18.5', stroke: 1.6),
    _El.path('M12 18.3L9.8 22H14.2Z', fill: true, stroke: 1.2),
  ],
  IslamicGlyph.qibla: [
    _El.circle(9.6, 14.4, 7.8),
    _El.path('M13.84 10.16L10.94 15.74L8.26 13.06Z', fill: true, stroke: 1.2),
    _El.path('M10.94 15.74L6.49 17.51L8.26 13.06', stroke: 1.2),
    _El.path('M16.8 1.4H22.6V2.8H16.8Z', fill: true, stroke: 0.6),
    _El.path('M16.8 3.9H22.6V7.2H16.8Z', fill: true, stroke: 0.6),
  ],
  IslamicGlyph.favourites: [
    _El.path(
      'M12 2.6L14.47 9.2L21.51 9.51L15.99 13.9L17.88 20.69L12 16.8L6.12 20.69L8.01 13.9L2.49 9.51L9.53 9.2Z',
    ),
  ],
  IslamicGlyph.morningEvening: [
    _El.path('M4.2 17A4.8 4.8 0 0 1 13.8 17'),
    _El.path(
      'M2.8 14.74L1.11 14.13M5.21 11.59L4.18 10.12M9 10.4L9 8.6M12.79 11.59L13.82 10.12M15.2 14.74L16.89 14.13',
      stroke: 1.6,
    ),
    _El.path('M1.5 17H22.5'),
    _El.path('M6 20.6H18', stroke: 1.6),
    _El.path(
      'M18.31 3.01A3.2 3.2 0 1 0 21.71 6.94A2.6 2.6 0 0 1 18.31 3.01Z',
      fill: true,
      stroke: 0.8,
    ),
  ],
  IslamicGlyph.names99: [
    _El.path(
      'M12 1.39L15.11 4.5L19.5 4.5L19.5 8.89L22.61 12L19.5 15.11L19.5 19.5L15.11 19.5L12 22.61L8.89 19.5L4.5 19.5L4.5 15.11L1.39 12L4.5 8.89L4.5 4.5L8.89 4.5Z',
      stroke: 1.8,
    ),
    _El.circle(12, 12, 1.9, fill: true, stroke: 0),
  ],
};

/// Every path string of [glyph], in drawing order (used by the test that keeps app and web identical).
@visibleForTesting
List<String> islamicGlyphPathData(IslamicGlyph glyph) => [
  for (final e in _glyphs[glyph]!)
    if (e.d != null) e.d!,
];

/// An Islamic glyph that behaves like [Icon]: size and colour default to the surrounding [IconTheme].
class IslamicIcon extends StatelessWidget {
  const IslamicIcon(
    this.glyph, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
  });
  final IslamicGlyph glyph;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final s = size ?? theme.size ?? 24;
    var c = color ?? theme.color ?? const Color(0xFF000000);
    final opacity = theme.opacity;
    if (color == null && opacity != null && opacity < 1) {
      c = c.withValues(alpha: c.a * opacity);
    }
    final icon = SizedBox.square(
      dimension: s,
      child: CustomPaint(painter: _GlyphPainter(glyph, c)),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: icon);
    return Semantics(label: semanticLabel, child: icon);
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color);
  final IslamicGlyph glyph;
  final Color color;

  static final Map<String, Path> _cache = {};

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    for (final e in _glyphs[glyph]!) {
      final path = e.d != null
          ? _cache.putIfAbsent(e.d!, () => parseSvgPath(e.d!))
          : (Path()..addOval(
              Rect.fromCircle(center: Offset(e.cx, e.cy), radius: e.r),
            ));
      if (e.fill) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.fill
            ..color = color
            ..isAntiAlias = true,
        );
      }
      if (e.stroke > 0) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = e.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = color
            ..isAntiAlias = true,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}

final _token = RegExp(r'[MLHVCQAZ]|-?(?:\d+\.?\d*|\.\d+)');

/// A small SVG path reader for the absolute commands these glyphs use: M L H V C Q A Z.
@visibleForTesting
Path parseSvgPath(String d) {
  final t = [for (final m in _token.allMatches(d)) m.group(0)!];
  final path = Path();
  var i = 0;
  var cmd = '';
  var cur = Offset.zero;
  var start = Offset.zero;
  double nx() => double.parse(t[i++]);
  bool isCmd(String s) => RegExp(r'^[A-Z]$').hasMatch(s);
  while (i < t.length) {
    if (isCmd(t[i])) cmd = t[i++];
    switch (cmd) {
      case 'M':
        cur = start = Offset(nx(), nx());
        path.moveTo(cur.dx, cur.dy);
        cmd = 'L'; // further pairs after M are lines
      case 'L':
        cur = Offset(nx(), nx());
        path.lineTo(cur.dx, cur.dy);
      case 'H':
        cur = Offset(nx(), cur.dy);
        path.lineTo(cur.dx, cur.dy);
      case 'V':
        cur = Offset(cur.dx, nx());
        path.lineTo(cur.dx, cur.dy);
      case 'C':
        final x1 = nx(), y1 = nx(), x2 = nx(), y2 = nx();
        cur = Offset(nx(), nx());
        path.cubicTo(x1, y1, x2, y2, cur.dx, cur.dy);
      case 'Q':
        final x1 = nx(), y1 = nx();
        cur = Offset(nx(), nx());
        path.quadraticBezierTo(x1, y1, cur.dx, cur.dy);
      case 'A':
        final rx = nx(), ry = nx(), rot = nx(), large = nx(), sweep = nx();
        cur = Offset(nx(), nx());
        path.arcToPoint(
          cur,
          radius: Radius.elliptical(rx, ry),
          rotation: rot,
          largeArc: large != 0,
          clockwise: sweep != 0,
        );
      case 'Z':
        path.close();
        cur = start;
        cmd = ''; // a number straight after Z is malformed
      default:
        throw FormatException('Unsupported path command "$cmd"', d);
    }
  }
  return path;
}

/// An app-bar title led by its glyph, e.g. the dua list or the tasbih page.
class IslamicTitle extends StatelessWidget {
  const IslamicTitle(this.glyph, this.text, {super.key, this.color});
  final IslamicGlyph glyph;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IslamicIcon(
        glyph,
        key: ValueKey('islamic-title-${glyph.name}'),
        size: 24,
        color: color,
      ),
      const SizedBox(width: 10),
      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ],
  );
}

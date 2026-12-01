import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app palette is navy / blue / sky / aqua + red (overdue, delete) + amber (late, snooze). Green is not part of it.
void main() {
  test('lib/ contains no green colours', () {
    final offenders = <String>[];
    final named = RegExp(
      r'\b(AppColors\.green|Colors\.(green|lightGreen|greenAccent|lime|teal|tealAccent))\b',
      caseSensitive: false,
    );
    final hex = RegExp(
      r'0x[Ff][Ff]([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})',
    );
    for (final f
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (l.trimLeft().startsWith('//')) continue;
        if (named.hasMatch(l)) offenders.add('${f.path}:${i + 1}  ${l.trim()}');
        for (final m in hex.allMatches(l)) {
          final r = int.parse(m.group(1)!, radix: 16),
              g = int.parse(m.group(2)!, radix: 16),
              b = int.parse(m.group(3)!, radix: 16);
          if (g > r + 25 && g > b + 15) {
            offenders.add('${f.path}:${i + 1}  green-ish ${m.group(0)}');
          }
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}

import 'package:app/l10n/lang.dart';
import 'package:app/utils/alarm_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => appLang.value = AppLang.en);

  group('brand → phone family', () {
    const cases = <(String, String, PhoneFamily)>[
      ('TECNO', 'TECNO', PhoneFamily.tecno),
      ('INFINIX', 'Infinix', PhoneFamily.tecno),
      ('itel', 'itel', PhoneFamily.tecno),
      ('TRANSSION', 'TECNO', PhoneFamily.tecno),
      ('Xiaomi', 'Xiaomi', PhoneFamily.xiaomi),
      ('Xiaomi', 'Redmi', PhoneFamily.xiaomi),
      ('Xiaomi', 'POCO', PhoneFamily.xiaomi),
      ('realme', 'realme', PhoneFamily.oppo),
      ('OPPO', 'OPPO', PhoneFamily.oppo),
      ('OnePlus', 'OnePlus', PhoneFamily.oppo),
      ('vivo', 'vivo', PhoneFamily.vivo),
      ('vivo', 'iQOO', PhoneFamily.vivo),
      ('samsung', 'samsung', PhoneFamily.samsung),
      ('HUAWEI', 'HUAWEI', PhoneFamily.huawei),
      ('HONOR', 'HONOR', PhoneFamily.huawei),
      ('Google', 'google', PhoneFamily.stock),
      ('motorola', 'motorola', PhoneFamily.stock),
      ('Walton', 'Walton', PhoneFamily.generic),
      ('Symphony', 'Symphony', PhoneFamily.generic),
      ('', '', PhoneFamily.generic),
    ];
    for (final (m, b, family) in cases) {
      test('$m / $b → ${family.name}', () {
        expect(phoneFamilyOf(m, b), family);
      });
    }

    test('the brand alone is enough when the manufacturer is odd', () {
      expect(phoneFamilyOf('unknown', 'Redmi'), PhoneFamily.xiaomi);
    });
  });

  group('every family has simple, complete steps in both languages', () {
    for (final f in PhoneFamily.values) {
      for (final lang in AppLang.values) {
        test('${f.name} / ${lang.name}', () {
          appLang.value = lang;
          final g = alarmGuideFor(f);
          expect(g.family, f);
          expect(g.title, isNotEmpty);
          expect(g.steps.length, inInclusiveRange(3, 6));
          for (final s in g.steps) {
            expect(s.text.trim(), isNotEmpty);
          }
          // the last step always sends the user back to "Test my alarm"
          expect(
            g.steps.last.text,
            lang == AppLang.bn
                ? contains('আমার অ্যালার্ম পরীক্ষা করুন')
                : contains('Test my alarm'),
          );
        });
      }
    }

    test('Bangla steps are Bangla (no untranslated English sentence)', () {
      for (final f in PhoneFamily.values) {
        for (final s in alarmGuideFor(f).steps) {
          expect(s.bn, matches(RegExp('[ঀ-৿]')), reason: s.en);
        }
      }
    });

    test('the named phone families mention their own system pages', () {
      String all(PhoneFamily f) =>
          alarmGuideFor(f).steps.map((s) => s.en).join(' ');
      expect(all(PhoneFamily.tecno), contains('Phone Master'));
      expect(all(PhoneFamily.tecno), contains('Autostart'));
      expect(all(PhoneFamily.xiaomi), contains('Autostart'));
      expect(all(PhoneFamily.xiaomi), contains('Battery saver'));
      expect(all(PhoneFamily.oppo), contains('auto-launch'));
      expect(all(PhoneFamily.vivo), contains('Background power consumption'));
      expect(all(PhoneFamily.samsung), contains('Never sleeping apps'));
      expect(all(PhoneFamily.huawei), contains('App launch'));
      expect(all(PhoneFamily.stock), contains('Unrestricted'));
    });
  });

  group('who gets the one-time nudge', () {
    test('brands known to stop alarms', () {
      for (final (m, b) in const [
        ('TECNO', 'TECNO'),
        ('INFINIX', 'Infinix'),
        ('itel', 'itel'),
        ('Xiaomi', 'Redmi'),
        ('Xiaomi', 'POCO'),
        ('realme', 'realme'),
        ('OPPO', 'OPPO'),
        ('vivo', 'vivo'),
      ]) {
        expect(brandKillsAlarms(m, b), isTrue, reason: '$m/$b');
      }
    });
    test('others are left alone', () {
      for (final (m, b) in const [
        ('samsung', 'samsung'),
        ('Google', 'google'),
        ('OnePlus', 'OnePlus'),
        ('Walton', 'Walton'),
        ('', ''),
      ]) {
        expect(brandKillsAlarms(m, b), isFalse, reason: '$m/$b');
      }
    });
  });
}

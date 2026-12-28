import 'package:app/l10n/lang.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('default language for a new install', () {
    test(
      'Bangladesh (time zone Asia/Dhaka) gets Bangla, even on an English phone',
      () {
        expect(
          langForRegion(
            timeZone: 'Asia/Dhaka',
            locales: const [Locale('en', 'US')],
          ),
          AppLang.bn,
        );
        expect(langForRegion(timeZone: 'Asia/Dacca'), AppLang.bn); // older id
      },
    );

    test('a Bangladesh locale (en_BD) gets Bangla wherever the clock is', () {
      expect(
        langForRegion(
          timeZone: 'Europe/London',
          locales: const [Locale('en', 'BD')],
        ),
        AppLang.bn,
      );
    });

    test('a phone set to Bangla gets Bangla in any country', () {
      expect(
        langForRegion(
          timeZone: 'America/New_York',
          locales: const [Locale('en', 'US'), Locale('bn')],
        ),
        AppLang.bn,
      );
      expect(
        langForRegion(
          timeZone: 'Asia/Kolkata',
          locales: const [Locale('bn', 'IN')],
        ),
        AppLang.bn,
      );
    });

    test('everywhere else gets English', () {
      for (final tz in [
        'America/New_York',
        'Europe/London',
        'Asia/Dubai',
        'Asia/Kuala_Lumpur',
        'Asia/Kolkata',
      ]) {
        expect(
          langForRegion(timeZone: tz, locales: const [Locale('en', 'US')]),
          AppLang.en,
          reason: tz,
        );
      }
      expect(langForRegion(), AppLang.en); // nothing known: English
    });

    test('a saved choice always wins over the default', () {
      final saved = defaultAppLang;
      addTearDown(() => defaultAppLang = saved);
      defaultAppLang = AppLang.en;
      expect(parseAppLang('bn'), AppLang.bn);
      expect(parseAppLang(null), AppLang.en);
      defaultAppLang = AppLang.bn;
      expect(parseAppLang('en'), AppLang.en);
      expect(parseAppLang(null), AppLang.bn);
    });
  });
}

// Bilingual UI (Bangla-first, English toggle).
//
// Every user-visible string is written as `tr('English', 'বাংলা')` right where it is used, so the two languages
// never drift apart and nothing needs a key lookup. Numbers go through [n] / [nums] so Bangla mode shows Bangla
// digits. Shared vocabulary with the website lives in shared/glossary.json — use those exact words.

import 'package:material_ui/material_ui.dart';

enum AppLang { bn, en }

/// SharedPreferences key of the chosen UI language ('bn' / 'en').
const kUiLangPrefKey = 'uiLang';

/// Language for a brand-new install. Gochano Life is Bangla-first; the test suite switches this to English
/// (test/flutter_test_config.dart) so existing English assertions keep working.
AppLang defaultAppLang = AppLang.bn;

/// The current UI language. Changing it re-renders the whole app (see [LangHost]).
final ValueNotifier<AppLang> appLang = ValueNotifier<AppLang>(defaultAppLang);

bool get isBn => appLang.value == AppLang.bn;

/// Picks the string for the current language.
String tr(String en, String bn) => isBn ? bn : en;

const _bnDigits = '০১২৩৪৫৬৭৮৯';

/// Replaces ASCII digits with Bangla digits (always, regardless of language).
String bnDigits(String s) =>
    s.replaceAllMapped(RegExp(r'[0-9]'), (m) => _bnDigits[int.parse(m[0]!)]);

/// A number (or anything containing digits) in the current language's digits.
String n(Object value) => isBn ? bnDigits('$value') : '$value';

/// Converts the digits inside an already-built string for the current language.
String nums(String s) => isBn ? bnDigits(s) : s;

/// Simple plural helper for English; Bangla has no plural forms ("৩টি কাজ").
String plural(int count, String one, String many) => count == 1 ? one : many;

Locale get appLocale => Locale(appLang.value.name);

AppLang parseAppLang(String? s) =>
    s == 'en' ? AppLang.en : (s == 'bn' ? AppLang.bn : defaultAppLang);

/// Re-renders everything under [root] after a language switch while KEEPING all state (open tab, scroll
/// position, half-typed forms). Const widgets that call [tr] would otherwise keep the old language.
void rebuildAllElements(Element root) {
  void visit(Element e) {
    e.markNeedsBuild();
    e.visitChildren(visit);
  }

  root.visitChildren(visit);
}

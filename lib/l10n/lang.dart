// Bilingual UI (Bangla-first, English toggle).
//
// Every user-visible string is written as `tr('English', 'বাংলা')` right where it is used, so the two languages
// never drift apart and nothing needs a key lookup. Numbers go through [n] / [nums] so Bangla mode shows Bangla
// digits. Shared vocabulary with the website lives in shared/glossary.json — use those exact words.

import 'package:material_ui/material_ui.dart';

enum AppLang { bn, en }

/// SharedPreferences key of the chosen UI language ('bn' / 'en').
const kUiLangPrefKey = 'uiLang';

/// SharedPreferences key of the language picked for this phone by [langForRegion] (not a user choice). The
/// background isolate, which never runs main(), reads it when no language was chosen.
const kUiLangAutoPrefKey = 'uiLangAuto';

/// Language for a brand-new install, used until the user picks one (a pick is saved under [kUiLangPrefKey] and
/// always wins). main() sets it from the phone with [langForRegion]: Bangla in Bangladesh, English elsewhere.
/// The test suite switches it to English (test/flutter_test_config.dart) so existing English assertions keep working.
AppLang defaultAppLang = AppLang.bn;

/// The default language for a phone: Bangla when it is in Bangladesh (time zone Asia/Dhaka, or a Bangladesh
/// locale such as en_BD) or set to Bangla anywhere; English otherwise. No location permission and no network:
/// only the time zone and the phone's language list.
AppLang langForRegion({String? timeZone, List<Locale> locales = const []}) {
  if (timeZone == 'Asia/Dhaka' || timeZone == 'Asia/Dacca') return AppLang.bn;
  for (final l in locales) {
    if (l.languageCode == 'bn' || l.countryCode == 'BD') return AppLang.bn;
  }
  return AppLang.en;
}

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

/// "মিজান" → "মিজানের", "এশা" → "এশার", "Kasem" → "Kasem-এর": the Bangla possessive of a name, joined to it
/// the way Bangla writes it. A name ending in a non-Bangla letter, a digit or a sign the ending can't follow
/// keeps the hyphen.
String bnPossessive(String name) {
  final s = name.trim();
  if (s.isEmpty) return s;
  return switch (_bnEnding(s)) {
    _BnEnd.vowel => '$sর',
    _BnEnd.consonant => '$sের',
    _BnEnd.other => '$s-এর',
  };
}

/// "মিজান" → "মিজানকে", "Kasem" → "Kasem-কে": a name as the object of a Bangla sentence.
String bnObject(String name) {
  final s = name.trim();
  if (s.isEmpty) return s;
  return _bnEnding(s) == _BnEnd.other ? '$s-কে' : '$sকে';
}

enum _BnEnd { vowel, consonant, other }

_BnEnd _bnEnding(String s) {
  final runes = s.runes.toList();
  var r = runes.last;
  // য় / ড় typed as letter + nukta
  if (r == 0x09BC && runes.length > 1) r = runes[runes.length - 2];
  const vowels = 'ািীুূৃেৈোৌঅআইঈউঊঋএঐওঔ';
  if (vowels.runes.contains(r)) return _BnEnd.vowel;
  // Bangla consonants ক–হ and ড় ঢ় য়
  if ((r >= 0x0995 && r <= 0x09B9) || (r >= 0x09DC && r <= 0x09DF)) {
    return _BnEnd.consonant;
  }
  return _BnEnd.other;
}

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

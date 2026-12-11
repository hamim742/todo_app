// Banglish ("kal bikel 5tay mayke phone korbo") -> the Bangla keywords the voice parser already understands.
//
// Only the date / time / repeat / reminder KEYWORDS are rewritten; every other word (the task name itself) is left
// exactly as the user said or typed it. Spelling varies a lot in Banglish, so every keyword lists its common spellings.
// Ambiguous English words (rat, rate, age ...) are deliberately not touched on their own.

const _b = r'(?<![A-Za-z0-9])';
const _e = r'(?![A-Za-z0-9])';

RegExp _re(String src) => RegExp('$_b(?:$src)$_e', caseSensitive: false);

/// Banglish spellings of the prayers -> the Bangla genitive the parser expects ("asorer pore" -> "আসরের পরে").
const _prayers = <(String, String)>[
  (r'fo?jo?r|fajr|fajar|fazr|fozor|fojor', 'ফজরের'),
  (r'jo?ho?r|zohr|zuhr|zuhur|zohor|johor|dhuhr|duhr', 'যোহরের'),
  (r'asr|asar|asor|ashor|asorer', 'আসরের'),
  (r'magh?rib|magh?reb|magrib', 'মাগরিবের'),
  (r'e?sha|isha|esa', 'এশার'),
  (r'jumm?a|jumm?ah|jumuah|jumu?a', 'জুমার'),
];

/// Multi-word phrases first, then single words. Order matters.
final List<(RegExp, String)> _rules = [
  // ---- reminder phrases
  (_re(r'mone\s*koriye\s*(?:dao|dio|din|dis|de)'), 'মনে করিয়ে দাও'),
  (_re(r'mone\s*korao'), 'মনে করাও'),
  // "10 minute age" / "1 ghonta age" / "2 ghonta pore"
  (
    _re(r'(\d{1,3})\s*(?:minute|minit|minut|min|mins)\s*(?:age|agey)'),
    r'$1 মিনিট আগে',
  ),
  (
    _re(
      r'(\d{1,3})\s*(?:ghonta|ghanta|ghonto|ghonta|ghontar|hour|hours)\s*(?:age|agey)',
    ),
    r'$1 ঘণ্টা আগে',
  ),
  (
    _re(r'(\d{1,3})\s*(?:minute|minit|minut|min|mins)\s*(?:pore|por|poro)'),
    r'$1 মিনিট পরে',
  ),
  (
    _re(r'(\d{1,3})\s*(?:ghonta|ghanta|ghonto|ghontar)\s*(?:pore|por|poro)'),
    r'$1 ঘণ্টা পরে',
  ),
  // ---- prayer anchors: "asorer pore", "magriber age", "jummar namajer pore", "bad esha"
  for (final (src, bn) in _prayers) ...[
    (
      _re('(?:$src)(?:\\s*e?r)?\\s*(?:namaj(?:er)?\\s*)?(?:pore|por|poro)'),
      '$bn পরে',
    ),
    (
      _re('(?:$src)(?:\\s*e?r)?\\s*(?:namaj(?:er)?\\s*)?(?:age|agey)'),
      '$bn আগে',
    ),
    (
      _re('(?:$src)(?:\\s*e?r)?\\s*(?:namaj(?:er)?\\s*)?(?:sh?omoy|sh?omoe)'),
      '$bn সময়',
    ),
    (_re('bad\\s*(?:$src)'), 'বাদ $bn'),
  ],
  // ---- days
  (_re(r'porshu(?:din)?|porsu'), 'পরশু'),
  (_re(r'agami\s*kal(?:ke)?|agamikal(?:ke)?'), 'আগামীকাল'),
  (_re(r'kal(?:ke)?'), 'কাল'),
  (_re(r'aa?j(?:ke|k)?'), 'আজ'),
  (_re(r'(?:agami|samner|porer)\s*(?:soptaho|shoptaho|week)'), 'আগামী সপ্তাহ'),
  // ---- repeat
  (_re(r'pr[oa]ti?din(?:e)?|prodin|roj|rojke'), 'প্রতিদিন'),
  (_re(r'pr[oa]ti\s*sh?optaho(?:e)?'), 'প্রতি সপ্তাহ'),
  (_re(r'pr[oa]ti\s*mash?(?:e)?'), 'প্রতি মাস'),
  (_re(r'pr[oa]ti\s*b[oa]chh?[oa]re?|pr[oa]ti\s*bosor'), 'প্রতি বছর'),
  // ---- priority
  (_re(r'(?:joruri|jaruri|zaruri|joruree)'), 'জরুরি'),
  (_re(r'gurutto?\s*pu?rno'), 'গুরুত্বপূর্ণ'),
  // ---- parts of the day
  (_re(r'sh?okal(?:e)?'), 'সকাল'),
  (_re(r'dupu?r(?:e)?|dupor(?:e)?|dhupur'), 'দুপুর'),
  (_re(r'bikel(?:e)?|bikal(?:e)?|bikale|bikeley'), 'বিকাল'),
  (_re(r'sh?on?dh?ya(?:y)?|sh?ondha(?:y)?|sandhya(?:y)?|shondhay'), 'সন্ধ্যা'),
  (_re(r'raa(?:t|te|tt)|rat(?:t|te)|ratri(?:te)?'), 'রাত'),
  // ---- weekdays
  (_re(r'robi?\s*bar(?:e)?'), 'রবিবার'),
  (_re(r'sh?om(?:o)?\s*bar(?:e)?'), 'সোমবার'),
  (_re(r'mong?ol\s*bar(?:e)?'), 'মঙ্গলবার'),
  (_re(r'budh?\s*bar(?:e)?'), 'বুধবার'),
  (
    _re(r'brihosh?pot[ie]\s*bar(?:e)?|brihospoti\s*bar|bristi?\s*bar'),
    'বৃহস্পতিবার',
  ),
  (_re(r'sh?ukro?\s*bar(?:e)?|jummah?'), 'শুক্রবার'),
  (_re(r'sh?oni\s*bar(?:e)?'), 'শনিবার'),
  // ---- "half past / quarter past / quarter to"
  (_re(r'sare|sade'), 'সাড়ে'),
  (_re(r'sh?oya|shoa'), 'সোয়া'),
  (_re(r'poune|pone|ponay'), 'পৌনে'),
];

// "5tay", "10 ta", "3te" -> "5টায়"
final RegExp _clock = RegExp(
  r'(?<![A-Za-z0-9:])(\d{1,2})\s*(?:tay|tai|ta|te|tar)(?![A-Za-z0-9])',
  caseSensitive: false,
);

/// Rewrites the Banglish date/time keywords in [input] to Bangla script. Text without Banglish is returned unchanged.
String normalizeBanglish(String input) {
  var s = input;
  if (!RegExp('[A-Za-z]').hasMatch(s)) return s;
  s = s.replaceAllMapped(_clock, (m) => '${m[1]}টায়');
  for (final (re, to) in _rules) {
    s = s.replaceAllMapped(re, (m) {
      var out = to;
      for (var i = 1; i <= m.groupCount; i++) {
        out = out.replaceAll('\$$i', m[i] ?? '');
      }
      return out;
    });
  }
  return s;
}

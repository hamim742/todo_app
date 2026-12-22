// Turns a spoken sentence (Bangla or English, or a mix) into task fields:
//   "আগামীকাল বিকাল ৫টায় মাকে ফোন করা"  ->  title "মাকে ফোন করা", tomorrow 17:00
//   "Call mom tomorrow at 5 pm"          ->  title "Call mom",     tomorrow 17:00
// Pure and dependency-free. This is a line-for-line port of frontend/src/utils/voiceParser.ts: both are tested
// against the same shared/voice-fixtures.json, so the app and the website behave identically.
// Banglish (Bangla in English letters: "kal bikel 5tay mayke phone korbo") is first rewritten by banglish.dart.

import 'banglish.dart';
import 'prayer_anchor.dart';
import 'prayer_times.dart';

/// What was understood from a spoken sentence.
class ParsedVoice {
  const ParsedVoice({
    required this.title,
    required this.dueAt,
    required this.remindBefore,
    required this.repeat,
    required this.priority,
    required this.language,
    this.anchor,
  });

  /// "asr:after" when the time was given as a prayer ("আসরের পরে"); [dueAt] is then that moment. See prayer_anchor.dart.
  final String? anchor;

  /// The task name with the date/time/repeat words removed.
  final String title;

  /// Resolved local date-time, or null when no date/time was spoken.
  final DateTime? dueAt;

  /// Minutes before the due time to ring, or null.
  final int? remindBefore;

  /// none | daily | weekly | monthly, or null when not spoken.
  final String? repeat;

  /// 'high' when the sentence said urgent/important, else null.
  final String? priority;

  /// 'bn' if the sentence contains any Bangla letters, otherwise 'en'.
  final String language;

  /// True when the sentence said anything besides the title (so a form should flash the filled fields).
  bool get hasDetails =>
      dueAt != null ||
      remindBefore != null ||
      repeat != null ||
      priority != null;

  @override
  String toString() =>
      'ParsedVoice($title, $dueAt, remind: $remindBefore, repeat: $repeat, priority: $priority, anchor: $anchor, $language)';
}

const _bn = r'ঀ-৿';
const _bnDigits = '০১২৩৪৫৬৭৮৯';

/// "tomorrow" and the ways it gets typed in a hurry ("tom" alone is a name: "Call Tom").
const _tomorrowSrc = r'(?:tomm?or+ow|tmrw|tmrow|tmr|2morr?ow|2moro|2mrw)';

/// A phrase that is not glued to other letters/digits (Bangla has no \b).
String _wordSrc(String src) =>
    '(?<![$_bn'
    'A-Za-z0-9])(?:$src)(?![$_bn'
    'A-Za-z0-9])';
RegExp _word(String src) =>
    RegExp(_wordSrc(src), caseSensitive: false, unicode: true);

String _toAscii(String s) =>
    s.replaceAllMapped(RegExp('[০-৯]'), (m) => '${_bnDigits.indexOf(m[0]!)}');

/// Removes the first match of [re] from [s]; returns the match and the remaining text.
({RegExpMatch? m, String rest}) _take(String s, RegExp re) {
  final m = re.firstMatch(s);
  if (m == null) return (m: null, rest: s);
  return (m: m, rest: '${s.substring(0, m.start)} ${s.substring(m.end)}');
}

const _wordNum = <String, int>{
  'এক': 1,
  'দুই': 2,
  'তিন': 3,
  'চার': 4,
  'পাঁচ': 5,
  'ছয়': 6,
  'সাত': 7,
  'আট': 8,
  'নয়': 9,
  'দশ': 10,
  'এগারো': 11,
  'বারো': 12,
};
final _bnHourWords = _wordNum.keys.join('|');

const _weekdaysEn = <String, int>{
  'sunday': 0,
  'monday': 1,
  'tuesday': 2,
  'wednesday': 3,
  'thursday': 4,
  'friday': 5,
  'saturday': 6,
};
const _weekdaysBn = <String, int>{
  'রবিবার': 0,
  'সোমবার': 1,
  'মঙ্গলবার': 2,
  'বুধবার': 3,
  'বৃহস্পতিবার': 4,
  'শুক্রবার': 5,
  'শনিবার': 6,
};
final _weekdayRe = [..._weekdaysEn.keys, ..._weekdaysBn.keys].join('|');

enum _Period { morning, noon, afternoon, evening, night }

final _periods = <(String, _Period)>[
  (_wordSrc(r'(?:this\s+)?morning|সকাল(?:ে)?'), _Period.morning),
  (_wordSrc(r'noon|দুপুর(?:ে)?'), _Period.noon),
  (
    _wordSrc(r'(?:this\s+)?afternoon|বিকাল(?:ে)?|বিকেল(?:ে)?'),
    _Period.afternoon,
  ),
  (
    _wordSrc(r'(?:this\s+)?evening|সন্ধ্যা(?:য়)?|সন্ধ্যে(?:য়)?'),
    _Period.evening,
  ),
  (_wordSrc(r'tonight|night|রাত(?:ে)?|রাত্রি(?:তে)?'), _Period.night),
];
const _periodDefaultHour = <_Period, int>{
  _Period.morning: 9,
  _Period.noon: 12,
  _Period.afternoon: 15,
  _Period.evening: 18,
  _Period.night: 21,
};

DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Days from [now] to the next [weekday] (0 = Sunday; never today: "Tuesday" said on a Tuesday means next week).
int _untilWeekday(DateTime now, int weekday) {
  final today = now.weekday % 7; // Dart: Mon=1..Sun=7 -> Sun=0
  final d = (weekday - today + 7) % 7;
  return d == 0 ? 7 : d;
}

int _hourWithPeriod(int h, _Period? p) {
  switch (p) {
    case _Period.morning:
      return h == 12 ? 0 : h;
    case _Period.noon:
      return h >= 1 && h <= 4 ? h + 12 : h; // 12 -> 12, 1-4 -> afternoon
    case _Period.afternoon:
    case _Period.evening:
      return h >= 1 && h < 12 ? h + 12 : h;
    case _Period.night:
      return h >= 6 && h < 12
          ? h + 12
          : (h == 12 ? 0 : h); // 6-11 -> evening/night, 12 -> midnight
    case null:
      // nothing said: 1-6 are almost always afternoon ("meeting at 4"), 7-11 morning, 12 noon
      return h >= 1 && h <= 6 ? h + 12 : h;
  }
}

final _fillers = <RegExp>[
  RegExp(
    r'(?<![A-Za-z])(?:please\s+)?remind\s+me(?:\s+to)?(?![A-Za-z])',
    caseSensitive: false,
  ),
  RegExp(
    r'(?<![A-Za-z])(?:please\s+)?(?:add|create|set)\s+(?:a\s+)?(?:new\s+)?(?:task|reminder|todo|to-do)(?:\s+to)?(?![A-Za-z])',
    caseSensitive: false,
  ),
  RegExp(r'(?<![A-Za-z])please(?![A-Za-z])', caseSensitive: false),
  RegExp(
    '(?<![$_bn])(?:আমাকে\\s+)?মনে\\s*করিয়ে\\s*(?:দাও|দিও|দিন)(?![$_bn])',
    unicode: true,
  ),
  RegExp('(?<![$_bn])মনে\\s*করাও(?![$_bn])', unicode: true),
  RegExp(
    '(?<![$_bn])(?:নতুন\\s+)?(?:টাস্ক|কাজ|রিমাইন্ডার)\\s*(?:যোগ|যুক্ত)\\s*(?:করো|কর|করুন)(?![$_bn])',
    unicode: true,
  ),
];

final _hasBangla = RegExp('[$_bn]');

// ---- prayer anchors ("আসরের পরে", "বাদ মাগরিব", "after Isha", "জুমার পরে")
const _bnPrayerSrc = [
  'ফজর(?:ের)?', // fajr
  '(?:যোহর|জোহর|যুহর|জুহর)(?:ের)?', // dhuhr
  '(?:আসর|আছর)(?:ের)?', // asr
  '(?:মাগরিব|মাগরেব)(?:ের)?', // maghrib
  '(?:এশা|ইশা)(?:র)?', // isha
  '(?:জুমা|জুম্মা|জুমআ)(?:র)?', // jumu'ah (= Dhuhr on Friday)
];
const _enPrayerSrc = [
  r'fajr|fajar|fozor|fojor|fazr',
  r'zuhr|zohr|zuhur|zohor|dhuhr|duhr|johor',
  r'asr|asar|asor',
  r'maghrib|magrib|maghreb',
  r'isha|esha',
  r"jumm?ah?|jumu'?ah|juma",
];
String _groups(List<String> src) => src.map((s) => '($s)').join('|');

/// "আসরের (নামাজের) পরে" / "আসরের সময়" — when: group 7.
final _bnAnchorRe = _word(
  '(?:${_groups(_bnPrayerSrc)})\\s*(?:নামাজ(?:ের)?\\s*)?(আগে|পরে|পর|সম(?:য়|য়)ে?|ওয়াক্তে)',
);

/// "বাদ আসর" (after).
final _bnBadRe = _word('বাদ\\s*(?:${_groups(_bnPrayerSrc)})(?:\\s*নামাজ)?');

/// "after (the) Asr (prayer)" — when: group 1.
final _enAnchorRe = _word(
  '(before|after|at)\\s+(?:the\\s+)?(?:${_groups(_enPrayerSrc)})(?:\\s+(?:prayers?|namaz|namaj|salah|salat))?',
);

/// Index 0–5 of the prayer group that matched, starting at capture group [first].
int _which(RegExpMatch m, int first) {
  for (var i = 0; i < 6; i++) {
    if (m.group(first + i) != null) return i;
  }
  return 2;
}

final _digitsOnly = RegExp(r'^\d+$');

/// Understands [raw] (as typed or spoken) relative to [now] (defaults to the current time).
ParsedVoice parseVoiceTask(String raw, {DateTime? now, District? district}) {
  final nowT = now ?? DateTime.now();
  final spoken = normalizeBanglish(raw);
  final language = _hasBangla.hasMatch(spoken) ? 'bn' : 'en';
  var s = ' ${_toAscii(spoken).replaceAll(RegExp('[।,;!?"“”]'), ' ')} ';
  ({RegExpMatch? m, String rest}) t;

  // ---- reminder lead time: "30 minutes before" / "১০ মিনিট আগে (মনে করাও)"
  int? remindBefore;
  t = _take(
    s,
    _word(
      r'(?:remind\s+me\s+)?(\d{1,3})\s*(minutes?|mins?|hours?|hrs?)\s+before',
    ),
  );
  if (t.m != null) {
    remindBefore =
        int.parse(t.m!.group(1)!) *
        (RegExp(r'^h', caseSensitive: false).hasMatch(t.m!.group(2)!) ? 60 : 1);
    s = t.rest;
  } else {
    t = _take(s, _word(r'(\d{1,3})\s*(মিনিট|ঘণ্টা|ঘন্টা)\s+আগে'));
    if (t.m != null) {
      remindBefore =
          int.parse(t.m!.group(1)!) * (t.m!.group(2) == 'মিনিট' ? 1 : 60);
      s = t.rest;
    }
  }

  // ---- repeat
  String? repeat;
  int? repeatWeekday;
  t = _take(s, _word('every\\s+($_weekdayRe)|প্রতি\\s*($_weekdayRe)(?:ে)?'));
  if (t.m != null) {
    repeat = 'weekly';
    final raw1 = t.m!.group(1) ?? t.m!.group(2)!;
    final name = raw1.toLowerCase();
    repeatWeekday = _weekdaysEn.containsKey(name)
        ? _weekdaysEn[name]
        : _weekdaysBn[raw1];
    s = t.rest;
  }
  if (repeat == null) {
    for (final (re, value) in <(RegExp, String)>[
      (_word(r'every\s*day|daily|each\s+day|প্রতিদিন|প্রত্যহ|দৈনিক'), 'daily'),
      (_word(r'every\s*week|weekly|প্রতি\s*সপ্তাহ(?:ে)?|সাপ্তাহিক'), 'weekly'),
      (_word(r'every\s*month|monthly|প্রতি\s*মাস(?:ে)?|মাসিক'), 'monthly'),
      (
        _word(
          r'every\s*year|yearly|annually|প্রতি\s*বছর(?:ে)?|প্রতি\s*বৎসর|বার্ষিক|বাৎসরিক',
        ),
        'yearly',
      ),
    ]) {
      t = _take(s, re);
      if (t.m != null) {
        repeat = value;
        s = t.rest;
        break;
      }
    }
  }

  // ---- priority
  String? priority;
  t = _take(
    s,
    _word(
      r'urgently|urgent|important|asap|high\s+priority|অতি\s*জরুরি|জরুরি|গুরুত্বপূর্ণ',
    ),
  );
  if (t.m != null) {
    priority = 'high';
    s = t.rest;
  }

  // ---- prayer anchor
  int? anchorPrayer; // 0 fajr … 4 isha, 5 jumu'ah
  AnchorWhen? anchorWhen;
  if ((t = _take(s, _bnAnchorRe)).m != null) {
    anchorPrayer = _which(t.m!, 1);
    final w = t.m!.group(7)!;
    anchorWhen = w == 'আগে'
        ? AnchorWhen.before
        : (w.startsWith('প') ? AnchorWhen.after : AnchorWhen.at);
    s = t.rest;
  } else if ((t = _take(s, _bnBadRe)).m != null) {
    anchorPrayer = _which(t.m!, 1);
    anchorWhen = AnchorWhen.after;
    s = t.rest;
  } else if ((t = _take(s, _enAnchorRe)).m != null) {
    anchorPrayer = _which(t.m!, 2);
    final w = t.m!.group(1)!.toLowerCase();
    anchorWhen = w == 'before'
        ? AnchorWhen.before
        : (w == 'after' ? AnchorWhen.after : AnchorWhen.at);
    s = t.rest;
  }

  // ---- relative: "in 2 hours" / "২ ঘণ্টা পরে"
  int? relativeMinutes;
  t = _take(
    s,
    _word(
      r'in\s+(?:(an?|half\s+an)\s+hour|(\d{1,3})\s*(minutes?|mins?|hours?|hrs?))',
    ),
  );
  if (t.m != null) {
    final m = t.m!;
    relativeMinutes = m.group(1) != null
        ? (RegExp('half', caseSensitive: false).hasMatch(m.group(1)!) ? 30 : 60)
        : int.parse(m.group(2)!) *
              (RegExp(r'^h', caseSensitive: false).hasMatch(m.group(3)!)
                  ? 60
                  : 1);
    s = t.rest;
  } else {
    t = _take(s, _word(r'(\d{1,3})\s*(মিনিট|ঘণ্টা|ঘন্টা)\s+(?:পরে|পর)'));
    if (t.m != null) {
      relativeMinutes =
          int.parse(t.m!.group(1)!) * (t.m!.group(2) == 'মিনিট' ? 1 : 60);
      s = t.rest;
    }
  }

  // ---- date words
  int? dayOffset;
  // common typos and Banglish spellings too: tomorow, tmrw, 2morrow, kal / kalke, porshu, ajke / aaj (same list as
  // the website's voiceParser.ts)
  t = _take(
    s,
    _word(
      'day\\s+after\\s+(?:$_tomorrowSrc)|পরশু(?:দিন)?|porshu(?:din)?|porsu(?:din)?|porshoo',
    ),
  );
  if (t.m != null) {
    dayOffset = 2;
  } else if ((t = _take(
        s,
        _word(
          '$_tomorrowSrc|আগামীকাল(?:কে)?|আগামী\\s*কাল|কাল(?:কে)?|agami\\s*kal(?:ke)?|kal(?:ke|k)?',
        ),
      )).m !=
      null) {
    dayOffset = 1;
  } else if ((t = _take(
        s,
        _word(r'today|tonight|tonite|আজ(?:কে)?|aaj(?:ke)?|ajke|ajk'),
      )).m !=
      null) {
    dayOffset = 0;
    // "tonight" also says WHEN; keep it for the period pass below
    if (RegExp('toni(?:ght|te)', caseSensitive: false).hasMatch(t.m![0]!)) {
      t = (m: t.m, rest: ' tonight ${t.rest}');
    }
  } else if ((t = _take(
        s,
        _word(
          r'(?:next|coming)\s+week|আগামী\s+সপ্তাহ(?:ে)?|সামনের\s+সপ্তাহ(?:ে)?|পরের\s+সপ্তাহ(?:ে)?',
        ),
      )).m !=
      null) {
    dayOffset = 7;
  } else if ((t = _take(
        s,
        _word(
          '(?:on\\s+|this\\s+|next\\s+|coming\\s+|পরের\\s+)?($_weekdayRe)(?:ে)?',
        ),
      )).m !=
      null) {
    final w = t.m!.group(1)!;
    final name = w.toLowerCase();
    final idx = _weekdaysEn.containsKey(name)
        ? _weekdaysEn[name]!
        : _weekdaysBn[w]!;
    dayOffset = _untilWeekday(nowT, idx);
  }
  if (dayOffset != null) s = t.rest;
  if (dayOffset == null && repeatWeekday != null) {
    dayOffset = _untilWeekday(nowT, repeatWeekday);
  }

  // ---- time of day
  _Period? period;
  for (final (src, p) in _periods) {
    t = _take(
      s,
      RegExp('(?:at\\s+|by\\s+)?$src', caseSensitive: false, unicode: true),
    );
    if (t.m != null) {
      period = p;
      s = t.rest;
      break;
    }
  }

  int? hour;
  var minute = 0;
  var explicitAmPm = false;
  void apply(int h, int m, [String? ap]) {
    hour = h;
    minute = m;
    if (ap != null) {
      explicitAmPm = true;
      final pm = RegExp(r'^p', caseSensitive: false).hasMatch(ap);
      hour = pm ? (h % 12) + 12 : h % 12;
    }
  }

  // English: 10:30 am · 5 pm · at 4
  if ((t = _take(
        s,
        _word(r'(?:at\s+|by\s+)?(\d{1,2}):(\d{2})\s*(a\.?m\.?|p\.?m\.?)?'),
      )).m !=
      null) {
    apply(int.parse(t.m!.group(1)!), int.parse(t.m!.group(2)!), t.m!.group(3));
    s = t.rest;
  } else if ((t = _take(
        s,
        _word(r'(?:at\s+|by\s+)?(\d{1,2})\s*(a\.?m\.?|p\.?m\.?)'),
      )).m !=
      null) {
    apply(int.parse(t.m!.group(1)!), 0, t.m!.group(2));
    s = t.rest;
  } else if ((t = _take(s, _word(r'(?:at|by)\s+(\d{1,2})'))).m != null) {
    apply(int.parse(t.m!.group(1)!), 0);
    s = t.rest;
  } else {
    // Bangla: [সাড়ে|সোয়া|পৌনে] ৫টায় · পাঁচটায় · ১০টা ৩০ মিনিটে
    final bnHour =
        '(\\d{1,2}|$_bnHourWords)\\s*(?:টা|টায়|টার|টি)|দুটো(?:য়)?|দুটায়';
    if ((t = _take(
          s,
          _word(
            '(?:(সাড়ে|সোয়া|পৌনে)\\s*)?(?:$bnHour)(?:\\s*(\\d{1,2})\\s*মিনিট(?:ে)?)?',
          ),
        )).m !=
        null) {
      final m = t.m!;
      final modifier = m.group(1);
      final token = m.group(2);
      var h = token == null
          ? 2
          : (_digitsOnly.hasMatch(token) ? int.parse(token) : _wordNum[token]!);
      var mi = m.group(3) != null ? int.parse(m.group(3)!) : 0;
      if (modifier == 'সাড়ে') {
        mi = 30;
      } else if (modifier == 'সোয়া') {
        mi = 15;
      } else if (modifier == 'পৌনে') {
        h = h == 1 ? 12 : h - 1;
        mi = 45;
      }
      apply(h, mi);
      s = t.rest;
    }
  }

  // ---- resolve to a concrete date-time
  DateTime? dueAt;
  int? h24;
  if (hour != null) {
    h24 = explicitAmPm ? hour : _hourWithPeriod(hour!, period);
  } else if (period != null) {
    h24 = _periodDefaultHour[period];
  }

  if (relativeMinutes != null) {
    final x = nowT.add(Duration(minutes: relativeMinutes));
    dueAt = DateTime(x.year, x.month, x.day, x.hour, x.minute);
  } else if (dayOffset != null) {
    final day = _addDays(_startOfDay(nowT), dayOffset);
    if (h24 != null) {
      dueAt = DateTime(day.year, day.month, day.day, h24, minute);
    } else if (dayOffset == 0) {
      dueAt = DateTime(
        nowT.year,
        nowT.month,
        nowT.day,
        nowT.hour + 1,
        0,
      ); // next full hour
    } else {
      dueAt = DateTime(day.year, day.month, day.day, 9, 0);
    }
  } else if (h24 != null) {
    final today = DateTime(nowT.year, nowT.month, nowT.day, h24, minute);
    // time already passed today -> the same time tomorrow
    dueAt = today.isAfter(nowT)
        ? today
        : DateTime(nowT.year, nowT.month, nowT.day + 1, h24, minute);
  }

  // a prayer anchor gives the time, unless a clock time or "in 2 hours" was also said
  String? anchor;
  if (anchorPrayer != null && hour == null && relativeMinutes == null) {
    final jumuah = anchorPrayer == 5;
    final a = PrayerAnchor(
      jumuah ? Prayer.dhuhr : Prayer.values[anchorPrayer],
      anchorWhen!,
    );
    final place = district ?? currentPrayerDistrict();
    DateTime day;
    if (dayOffset != null) {
      day = _addDays(_startOfDay(nowT), dayOffset);
    } else if (jumuah) {
      final today = nowT.weekday % 7;
      final toFriday = (5 - today + 7) % 7;
      day = _addDays(_startOfDay(nowT), toFriday);
      if (!a.timeOn(day, place).isAfter(nowT)) day = _addDays(day, 7);
    } else {
      day = _startOfDay(nowT);
      if (!a.timeOn(day, place).isAfter(nowT)) day = _addDays(day, 1);
    }
    final at = a.timeOn(day, place);
    dueAt = DateTime(at.year, at.month, at.day, at.hour, at.minute);
    anchor = a.encode();
  }

  // ---- what's left is the title
  for (final re in _fillers) {
    s = _take(s, re).rest;
  }
  var title = s
      .replaceAll(RegExp(r'[:\-–—]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  title = title
      .replaceFirst(RegExp(r'^(?:to|and|then)\s+', caseSensitive: false), '')
      .replaceFirst(
        RegExp(r'\s+(?:at|on|by|in|for|to|and|then)$', caseSensitive: false),
        '',
      )
      .trim();
  if (title.isEmpty) {
    title = _toAscii(raw).replaceAll(RegExp(r'\s+'), ' ').trim();
  }
  if (title.isNotEmpty) {
    title = title.substring(0, 1).toUpperCase() + title.substring(1);
  }

  return ParsedVoice(
    title: title,
    dueAt: dueAt,
    remindBefore: remindBefore,
    repeat: repeat,
    priority: priority,
    language: language,
    anchor: anchor,
  );
}

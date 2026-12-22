// The Ibadat section's content: kalimas, the duas of salah, short surahs, daily duas, morning & evening adhkar,
// the 99 names of Allah, dhikr for the tasbih counter, the rak'ah table and step-by-step rules. All of it lives in assets/ibadat/ibadat.json (generated, reviewed
// separately — never edited by hand here); this file only parses it.

import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../widgets/islamic_icons.dart';

const kIbadatAsset = 'assets/ibadat/ibadat.json';

/// The reading lists. [jsonKey] is the list's key in the JSON.
enum IbadatCategory {
  kalima('kalimas'),
  salahDua('salah_duas'),
  surah('surahs'),
  daily('daily_duas'),
  morning('morning_evening');

  const IbadatCategory(this.jsonKey);
  final String jsonKey;

  String get title => switch (this) {
    kalima => tr('Kalimas', 'কালেমা'),
    salahDua => tr('Duas of salah', 'নামাজের দোয়া'),
    surah => tr('Surahs for salah', 'নামাজের সূরা'),
    daily => tr('Daily duas', 'দৈনন্দিন দোয়া'),
    morning => tr('Morning & evening', 'সকাল-সন্ধ্যার আমল'),
  };

  /// The list's glyph — draw it with `IslamicIcon(category.icon)`.
  IslamicGlyph get icon => switch (this) {
    kalima => IslamicGlyph.kalima,
    salahDua => IslamicGlyph.salahDua,
    surah => IslamicGlyph.surah,
    daily => IslamicGlyph.daily,
    morning => IslamicGlyph.morningEvening,
  };
}

String _s(Map<String, dynamic> j, String k) => (j[k] as String?) ?? '';

String? _blankToNull(Object? v) {
  final t = v is String ? v.trim() : '';
  return t.isEmpty ? null : t;
}

String? _opt(Map<String, dynamic> j, String k) {
  final v = j[k];
  if (v is String && v.trim().isNotEmpty) return v;
  return null;
}

/// A kalima, dua or surah: Arabic, pronunciation and meaning in both languages.
class IbadatItem {
  IbadatItem({
    required this.id,
    required this.category,
    required this.titleBn,
    required this.titleEn,
    required this.arabic,
    required this.pronBn,
    required this.pronEn,
    required this.meaningBn,
    required this.meaningEn,
    this.whenBn,
    this.whenEn,
    this.ref,
    this.repeat,
    this.sourceUrl,
    this.gradeNote,
    this.gradeNoteEn,
    this.links = const [],
  });

  factory IbadatItem.fromJson(Map<String, dynamic> j, IbadatCategory c) =>
      IbadatItem(
        id: _s(j, 'id'),
        category: c,
        titleBn: _s(j, 'title_bn'),
        titleEn: _s(j, 'title_en'),
        arabic: _s(j, 'arabic'),
        pronBn: _s(j, 'pron_bn'),
        pronEn: _s(j, 'pron_en'),
        meaningBn: _s(j, 'meaning_bn'),
        meaningEn: _s(j, 'meaning_en'),
        whenBn: _opt(j, 'when_bn'),
        whenEn: _opt(j, 'when_en'),
        ref: _opt(j, 'ref'),
        repeat: (j['repeat'] as num?)?.toInt(),
        sourceUrl: _opt(j, 'source_url'),
        gradeNote: _opt(j, 'grade_note'),
        gradeNoteEn: _opt(j, 'grade_note_en'),
        links: [for (final l in (j['links'] as List? ?? const [])) '$l'],
      );

  final String id;
  final IbadatCategory category;
  final String titleBn, titleEn, arabic, pronBn, pronEn, meaningBn, meaningEn;
  final String? whenBn, whenEn, ref;

  /// How many times it is said (e.g. 3 in rukūʿ), when the content says so.
  final int? repeat;

  /// Where the source can be read online (sunnah.com, quran.com…): the ref becomes a link.
  final String? sourceUrl;

  /// A short note on the hadith's grade / wording, shown small under the source.
  final String? gradeNote;

  /// English version of [gradeNote] (shown in the English UI when present).
  final String? gradeNoteEn;

  /// The note in the current UI language.
  String? get gradeNoteText => isBn ? gradeNote : (gradeNoteEn ?? gradeNote);

  /// Ids of related items or dhikr (the three Quls → their surahs, a dhikr → the tasbih counter).
  final List<String> links;

  String get title => tr(titleEn, titleBn);
  String get pron => tr(pronEn, pronBn);
  String get meaning => tr(meaningEn, meaningBn);
  String? get when => isBn ? (whenBn ?? whenEn) : (whenEn ?? whenBn);

  /// The pronunciation's first line / sentence, for list cards.
  String get pronPreview {
    final p = pron.trim();
    final cut = p.indexOf(RegExp(r'[\n।.]'));
    return cut > 0 ? p.substring(0, cut).trim() : p;
  }

  /// What "Copy" and "Share" send: Arabic, pronunciation and meaning.
  String shareText() {
    final b = StringBuffer()
      ..writeln(title)
      ..writeln()
      ..writeln(arabic)
      ..writeln()
      ..writeln(pron)
      ..writeln()
      ..writeln(meaning);
    if (ref != null) b.writeln('(${ref!})');
    return b.toString().trim();
  }

  /// All the text the search looks through, folded for matching.
  late final String _haystack = foldForSearch(
    [
      titleBn,
      titleEn,
      pronBn,
      pronEn,
      meaningBn,
      meaningEn,
      arabic,
      id.replaceAll('-', ' '),
    ].join('\n'),
  );

  bool matches(String foldedQuery) => _haystack.contains(foldedQuery);

  bool matchesAny(Iterable<String> foldedQueries) =>
      foldedQueries.any(_haystack.contains);
}

/// Lower-case, Latin diacritics dropped (ā → a, ḥ → h), Arabic vowel marks dropped, apostrophes and ʿ removed, so
/// "subhanallah" finds "Subḥānallāh". Bangla long and short vowels count as the same (ী = ি, ূ = ু, ঈ = ই,
/// ঊ = উ) and the chandrabindu is dropped, so "কুরসী" finds "কুরসি".
String foldForSearch(String s) {
  const from = 'āáàâäīíìîïūúùûüēéèêëōóòôöḥḍṣṭẓḍġñçʾʿ’\'`ীূঈঊ';
  const to = 'aaaaaiiiiiuuuuueeeeeooooohdstzdgnc     িুইউ';
  final out = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    // Arabic harakat, superscript alif, tatweel; Bangla chandrabindu and nukta
    if ((r >= 0x064B && r <= 0x065F) ||
        r == 0x0670 ||
        r == 0x0640 ||
        r == 0x0981 ||
        r == 0x09BC) {
      continue;
    }
    // য় ড় ঢ় typed as one letter or as letter + nukta: the same
    if (r == 0x09DF || r == 0x09DC || r == 0x09DD) {
      out.writeCharCode(switch (r) {
        0x09DF => 0x09AF,
        0x09DC => 0x09A1,
        _ => 0x09A2,
      });
      continue;
    }
    final ch = String.fromCharCode(r);
    final i = from.indexOf(ch);
    if (i < 0) {
      out.write(ch);
    } else if (to[i] != ' ') {
      out.write(to[i]);
    }
  }
  return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Words people type for the same thing — Banglish spellings, Bangla spellings and English. A query containing
/// one of them also looks for the others (compared after [foldForSearch]).
const ibadatAliases = <List<String>>[
  [
    'kalima',
    'kalema',
    'kalimah',
    'kalma',
    'কালিমা',
    'কালেমা',
    'কলেমা',
    'কলিমা',
  ],
  [
    'durood',
    'durud',
    'darood',
    'darud',
    'durod',
    'salawat',
    'দরুদ',
    'দুরুদ',
    'দরুদে',
  ],
  ['kursi', 'kursee', 'kursy', 'কুরসি'],
  [
    'wudu',
    'wuzu',
    'wudhu',
    'wuzoo',
    'oju',
    'ozu',
    'ojhu',
    'অজু',
    'অযু',
    'ওজু',
    'ওযু',
  ],
  ['sleep', 'ghum', 'ঘুম'],
  ['eating', 'eat', 'khawa', 'khaoa', 'khabar', 'খাওয়া', 'খাবার'],
  ['namaz', 'namaj', 'salah', 'salat', 'prayer', 'নামাজ', 'নামায', 'সালাত'],
  ['fatiha', 'fateha', 'fatihah', 'ফাতিহা', 'ফাতেহা'],
  ['dua', 'doa', 'doya', 'দোয়া', 'দোআ', 'দুআ'],
  ['witr', 'vitr', 'bitr', 'বিতর', 'বেতের'],
  ['sahu', 'sahw', 'sahoo', 'সাহু'],
  ['forbidden', 'makruh', 'nishiddho', 'নিষিদ্ধ', 'নিষেধ', 'মাকরুহ'],
  ['sana', 'thana', 'সানা'],
  [
    'নামাজের নিয়ম',
    'নামাজ পড়ার নিয়ম',
    'how to pray',
    'namaz er niyom',
    'namazer niyom',
    'namaz porar niyom',
  ],
  ['qunut', 'qunoot', 'kunut', 'কুনুত'],
  ['tashahhud', 'tashahud', 'attahiyatu', 'তাশাহহুদ', 'আত্তাহিয়্যাতু'],
  [
    'sayyidul',
    'sayyid',
    'saiyidul',
    'sayedul',
    'সাইয়্যিদুল',
    'সাইয়েদুল',
    'সায়্যিদুল',
  ],
  ['istighfar', 'istigfar', 'estegfar', 'istegfar', 'ইস্তিগফার', 'ইস্তেগফার'],
  ['morning', 'sokal', 'shokal', 'সকাল', 'সকালে'],
  ['evening', 'sondha', 'shondha', 'সন্ধ্যা', 'সন্ধ্যায়'],
];

final _foldedAliases = [
  for (final g in ibadatAliases) [for (final t in g) foldForSearch(t)],
];

/// [query] (folded) and the same query with each alias swapped in.
Set<String> expandSearchQuery(String folded) {
  final out = {folded};
  for (final group in _foldedAliases) {
    for (final t in group) {
      if (!folded.contains(t)) continue;
      for (final u in group) {
        if (u != t) out.add(folded.replaceAll(t, u));
      }
    }
  }
  return out;
}

/// A phrase for the tasbih counter, with the usual count.
@immutable
class Dhikr {
  const Dhikr({
    required this.id,
    required this.arabic,
    required this.pronBn,
    required this.pronEn,
    required this.meaningBn,
    required this.meaningEn,
    required this.target,
  });

  factory Dhikr.fromJson(Map<String, dynamic> j) => Dhikr(
    id: _s(j, 'id'),
    arabic: _s(j, 'arabic'),
    pronBn: _s(j, 'pron_bn'),
    pronEn: _s(j, 'pron_en'),
    meaningBn: _s(j, 'meaning_bn'),
    meaningEn: _s(j, 'meaning_en'),
    target: (j['target'] as num?)?.toInt() ?? 33,
  );

  final String id, arabic, pronBn, pronEn, meaningBn, meaningEn;
  final int target;

  String get pron => tr(pronEn, pronBn);
  String get meaning => tr(meaningEn, meaningBn);
}

/// Several dhikr said one after the other (after salah: 33 · 33 · 34).
@immutable
class DhikrSequence {
  const DhikrSequence({
    required this.id,
    required this.titleBn,
    required this.titleEn,
    required this.noteBn,
    required this.noteEn,
    required this.steps,
    this.ref,
  });

  factory DhikrSequence.fromJson(Map<String, dynamic> j) => DhikrSequence(
    id: _s(j, 'id'),
    titleBn: _s(j, 'title_bn'),
    titleEn: _s(j, 'title_en'),
    noteBn: _s(j, 'note_bn'),
    noteEn: _s(j, 'note_en'),
    steps: [for (final s in (j['steps'] as List? ?? const [])) '$s'],
    ref: _opt(j, 'ref'),
  );

  final String id, titleBn, titleEn, noteBn, noteEn;

  /// Dhikr ids, in order.
  final List<String> steps;
  final String? ref;

  String get title => tr(titleEn, titleBn);
  String get note => tr(noteEn, noteBn);
}

/// One block of a waqt's rak'ahs ("4 sunnah muakkadah").
@immutable
class RakatPart {
  const RakatPart(this.kind, this.count);
  final String kind;
  final int count;
  bool get isFard => kind == 'fard';
}

@immutable
class RakatWaqt {
  const RakatWaqt({
    required this.id,
    required this.bn,
    required this.en,
    required this.parts,
  });

  factory RakatWaqt.fromJson(Map<String, dynamic> j) => RakatWaqt(
    id: _s(j, 'id'),
    bn: _s(j, 'bn'),
    en: _s(j, 'en'),
    parts: [
      for (final p in (j['parts'] as List? ?? const []))
        RakatPart('${(p as Map)['kind']}', (p['count'] as num?)?.toInt() ?? 0),
    ],
  );

  final String id, bn, en;
  final List<RakatPart> parts;

  String get name => tr(en, bn);
  int get total => parts.fold(0, (a, p) => a + p.count);
  int get fard => parts.where((p) => p.isFard).fold(0, (a, p) => a + p.count);
}

/// A bilingual line of a rule; [links] are ids of [IbadatItem]s to open.
@immutable
class RuleLine {
  const RuleLine({required this.bn, required this.en, this.links = const []});

  factory RuleLine.fromJson(Map<String, dynamic> j) => RuleLine(
    bn: _s(j, 'bn'),
    en: _s(j, 'en'),
    links: [for (final l in (j['links'] as List? ?? const [])) '$l'],
  );

  final String bn, en;
  final List<String> links;
  String get text => tr(en, bn);
}

@immutable
class RuleSection {
  const RuleSection({
    required this.id,
    required this.titleBn,
    required this.titleEn,
    required this.steps,
    required this.notes,
  });

  factory RuleSection.fromJson(Map<String, dynamic> j) => RuleSection(
    id: _s(j, 'id'),
    titleBn: _s(j, 'title_bn'),
    titleEn: _s(j, 'title_en'),
    steps: [
      for (final s in (j['steps'] as List? ?? const []))
        RuleLine.fromJson((s as Map).cast<String, dynamic>()),
    ],
    notes: [
      for (final s in (j['notes'] as List? ?? const []))
        RuleLine.fromJson((s as Map).cast<String, dynamic>()),
    ],
  );

  final String id, titleBn, titleEn;
  final List<RuleLine> steps, notes;
  String get title => tr(titleEn, titleBn);

  /// What the search looks through for a rule: its titles and id (not every step, which would match too much).
  String get _haystack =>
      foldForSearch('$titleBn\n$titleEn\n${id.replaceAll('-', ' ')}');

  bool matchesAny(Iterable<String> foldedQueries) =>
      foldedQueries.any(_haystack.contains);

  /// Every word of [folded] (or an alias of it) is in the title: "নিষিদ্ধ সময়" finds "যে সময় নামাজ পড়া নিষেধ".
  bool matchesWords(String folded) {
    final h = _haystack;
    final words = folded.split(' ').where((w) => w.length >= 2).toList();
    return words.isNotEmpty &&
        words.every((w) => expandSearchQuery(w).any(h.contains));
  }
}

/// One of the 99 names of Allah.
class Name99 {
  Name99({
    required this.n,
    required this.arabic,
    required this.bn,
    required this.en,
    required this.meaningBn,
    required this.meaningEn,
  });

  factory Name99.fromJson(Map<String, dynamic> j) => Name99(
    n: (j['n'] as num?)?.toInt() ?? 0,
    arabic: _s(j, 'arabic'),
    bn: _s(j, 'bn'),
    en: _s(j, 'en'),
    meaningBn: _s(j, 'meaning_bn'),
    meaningEn: _s(j, 'meaning_en'),
  );

  /// Its number in the list, 1…99.
  final int n;
  final String arabic, bn, en, meaningBn, meaningEn;

  /// The transliteration in the app's language.
  String get name => tr(en, bn);
  String get meaning => tr(meaningEn, meaningBn);

  late final String _haystack = foldForSearch(
    [bn, en, meaningBn, meaningEn, arabic].join('\n'),
  );

  /// Every word of [folded] (or an alias of it) is in the name, its meaning or its Arabic.
  bool matchesWords(String folded) {
    final words = folded.split(' ').where((w) => w.isNotEmpty).toList();
    return words.isNotEmpty &&
        words.every((w) => expandSearchQuery(w).any(_haystack.contains));
  }
}

/// The 99 names with where they come from and the notes on the list's grading and numbering.
@immutable
class Names99 {
  const Names99({
    required this.source,
    required this.sourceUrl,
    required this.gradingNoteBn,
    required this.gradingNoteEn,
    required this.editionNote,
    this.editionNoteBn = '',
    required this.names,
  });

  factory Names99.fromJson(Map<String, dynamic> j) => Names99(
    source: _s(j, 'source'),
    sourceUrl: _opt(j, 'source_url'),
    gradingNoteBn: _s(j, 'grading_note_bn'),
    gradingNoteEn: _s(j, 'grading_note_en'),
    editionNote: _s(j, 'edition_note'),
    editionNoteBn: _s(j, 'edition_note_bn'),
    names: [
      for (final e in (j['names'] as List? ?? const []))
        Name99.fromJson((e as Map).cast<String, dynamic>()),
    ],
  );

  static const empty = Names99(
    source: '',
    sourceUrl: null,
    gradingNoteBn: '',
    gradingNoteEn: '',
    editionNote: '',
    names: [],
  );

  final String source, gradingNoteBn, gradingNoteEn, editionNote, editionNoteBn;

  /// The edition note in the current UI language.
  String get editionNoteText =>
      isBn && editionNoteBn.isNotEmpty ? editionNoteBn : editionNote;
  final String? sourceUrl;
  final List<Name99> names;

  String get gradingNote => tr(gradingNoteEn, gradingNoteBn);

  /// Names matching [query]: a number ("৯৯" or "99") finds that name; otherwise every word must be in the
  /// transliteration (either language), the meaning or the Arabic.
  List<Name99> search(String query) {
    final digits = query.trim().replaceAllMapped(
      RegExp('[০-৯]'),
      (m) => '${m[0]!.codeUnitAt(0) - 0x09E6}',
    );
    if (RegExp(r'^\d+$').hasMatch(digits)) {
      final k = int.parse(digits);
      return [
        for (final x in names)
          if (x.n == k) x,
      ];
    }
    final q = foldForSearch(digits);
    if (q.isEmpty) return const [];
    return [
      for (final x in names)
        if (x.matchesWords(q)) x,
    ];
  }
}

/// Everything in ibadat.json.
class IbadatContent {
  IbadatContent._({
    required this.noteBn,
    required this.noteEn,
    this.reviewedBy,
    this.reviewedOn,
    required Map<IbadatCategory, List<IbadatItem>> lists,
    required this.dhikr,
    required this.sequences,
    required this.rakats,
    required this.rakatKinds,
    required this.rules,
    this.names99 = Names99.empty,
  }) : _lists = lists {
    for (final l in lists.values) {
      for (final it in l) {
        _byId.putIfAbsent(it.id, () => it);
      }
    }
  }

  factory IbadatContent.parse(String source) {
    final j = (jsonDecode(source) as Map).cast<String, dynamic>();
    List<Map<String, dynamic>> list(String k) => [
      for (final e in (j[k] as List? ?? const []))
        (e as Map).cast<String, dynamic>(),
    ];
    final meta = ((j['meta'] as Map?) ?? const {}).cast<String, dynamic>();
    final kinds = ((j['rakat_kinds'] as Map?) ?? const {})
        .cast<String, dynamic>();
    return IbadatContent._(
      noteBn: _s(meta, 'note_bn'),
      noteEn: _s(meta, 'note_en'),
      reviewedBy: _blankToNull(meta['reviewed_by']),
      reviewedOn: _blankToNull(meta['reviewed_on']),
      lists: {
        for (final c in IbadatCategory.values)
          c: [for (final e in list(c.jsonKey)) IbadatItem.fromJson(e, c)],
      },
      dhikr: [for (final e in list('dhikr')) Dhikr.fromJson(e)],
      sequences: [for (final e in list('sequences')) DhikrSequence.fromJson(e)],
      rakats: [for (final e in list('rakats')) RakatWaqt.fromJson(e)],
      rakatKinds: {
        for (final e in kinds.entries)
          e.key: (
            bn: '${(e.value as Map)['bn'] ?? e.key}',
            en: '${(e.value as Map)['en'] ?? e.key}',
          ),
      },
      rules: [for (final e in list('rules')) RuleSection.fromJson(e)],
      names99: j['names99'] is Map
          ? Names99.fromJson((j['names99'] as Map).cast<String, dynamic>())
          : Names99.empty,
    );
  }

  final String noteBn, noteEn;

  /// The scholar who checked the content and when ("YYYY-MM-DD"): `meta.reviewed_by` / `meta.reviewed_on`, null
  /// until someone signs off (tool/ibadat_gen.py).
  final String? reviewedBy, reviewedOn;

  /// Signed off: both the name and the date are set.
  bool get reviewed => reviewedBy != null && reviewedOn != null;
  final Map<IbadatCategory, List<IbadatItem>> _lists;
  final Map<String, IbadatItem> _byId = {};
  final List<Dhikr> dhikr;
  final List<DhikrSequence> sequences;
  final List<RakatWaqt> rakats;
  final Map<String, ({String bn, String en})> rakatKinds;
  final List<RuleSection> rules;

  /// The 99 names of Allah (empty if the JSON has none).
  final Names99 names99;

  String get note => tr(noteEn, noteBn);

  List<IbadatItem> itemsOf(IbadatCategory c) => _lists[c] ?? const [];

  /// Every kalima, dua and surah, in the order of the categories.
  List<IbadatItem> get allItems => [
    for (final c in IbadatCategory.values) ...itemsOf(c),
  ];

  IbadatItem? item(String id) => _byId[id];

  Dhikr? dhikrById(String id) => dhikr.where((d) => d.id == id).firstOrNull;

  DhikrSequence? sequence(String id) =>
      sequences.where((s) => s.id == id).firstOrNull;

  String kindName(String kind) {
    final k = rakatKinds[kind];
    if (k == null) return kind;
    return tr(k.en, k.bn);
  }

  /// Items whose titles, pronunciations, meanings (or Arabic) contain [query]. Title matches come first.
  /// Aliases count too ("kalema" → কালেমা, "oju" → অজু, "কুরসী" → কুরসি).
  List<IbadatItem> search(String query) {
    final q = foldForSearch(query);
    if (q.isEmpty) return const [];
    final qs = expandSearchQuery(q);
    final hits = allItems.where((i) => i.matchesAny(qs)).toList();
    int rank(IbadatItem i) {
      final t = foldForSearch('${i.titleBn}\n${i.titleEn}');
      return qs.any(t.contains) ? 0 : 1;
    }

    hits.sort((a, b) => rank(a).compareTo(rank(b)));
    return hits;
  }

  /// Rule sections (wudu, how to pray, witr, sahw, forbidden times…) whose title matches [query].
  List<RuleSection> searchRules(String query) {
    final q = foldForSearch(query);
    if (q.isEmpty) return const [];
    final qs = expandSearchQuery(q);
    return rules.where((r) => r.matchesAny(qs) || r.matchesWords(q)).toList();
  }

  /// The pool "Dua of the day" picks from: the daily duas, then the duas of salah.
  List<IbadatItem> get duaPool => [
    ...itemsOf(IbadatCategory.daily),
    ...itemsOf(IbadatCategory.salahDua),
  ];

  /// The same dua all day, a different one the next day (by day of the year).
  IbadatItem? duaOfTheDay(DateTime now) {
    final pool = duaPool;
    if (pool.isEmpty) return null;
    final start = DateTime.utc(now.year);
    final day = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(start).inDays;
    return pool[(day + now.year) % pool.length];
  }

  /// Rule links that point to no item, and item links that point to neither an item nor a dhikr (should be
  /// empty; checked by a test).
  List<String> brokenLinks() => [
    for (final r in rules)
      for (final l in [...r.steps, ...r.notes])
        for (final id in l.links)
          if (item(id) == null) '${r.id}→$id',
    for (final i in allItems)
      for (final id in i.links)
        if (item(id) == null && dhikrById(id) == null) '${i.id}→$id',
  ];

  /// The 99 names matching [query] (see [Names99.search]).
  List<Name99> searchNames(String query) => names99.search(query);

  // ------------------------------------------------------------------ loading
  static Future<IbadatContent>? _cache;

  /// Parsed once per app run. Reads the bytes and decodes here (AssetBundle.loadString hands big files to an
  /// isolate, which never finishes inside a widget test's fake clock).
  static Future<IbadatContent> load({AssetBundle? bundle}) =>
      _cache ??= (bundle ?? rootBundle)
          .load(kIbadatAsset)
          .then(
            (data) => IbadatContent.parse(
              utf8.decode(
                data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
              ),
            ),
          );

  /// The content once [load] has finished (null before).
  static IbadatContent? loaded;

  /// [load], remembering the result in [loaded]. Plain `then` on purpose: an `async` version of this never
  /// completed inside the full-app widget tests (fake clock + the HTTP client zone).
  static Future<IbadatContent> ensure() {
    final c = loaded;
    if (c != null) return Future.value(c);
    return load().then(
      (c) => loaded = c,
      onError: (Object e, StackTrace s) {
        _cache = null; // try again next time
        Error.throwWithStackTrace(e, s);
      },
    );
  }

  @visibleForTesting
  static void setForTest(IbadatContent? c) {
    loaded = c;
    _cache = c == null ? null : Future.value(c);
  }
}

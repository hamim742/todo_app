/// Notes (নোট): plain text or a checklist, with an optional colour and a pin. Cached on the phone and synced
/// through the outbox like tasks and goals.
library;

import 'package:flutter/widgets.dart' show StringCharacters;

/// The server's limits (the editor enforces them with maxLength).
const kNoteTitleMax = 200;
const kNoteBodyMax = 20000;
const kNoteItemsMax = 200;
const kNoteItemMax = 500;

/// The colour keys the server accepts (null = no colour).
const kNoteColors = ['sky', 'aqua', 'navy', 'amber', 'rose', 'slate'];

/// One line of a checklist.
class NoteItem {
  const NoteItem(this.text, {this.done = false});
  final String text;
  final bool done;

  Map<String, dynamic> toJson() => {'text': text, 'done': done};

  factory NoteItem.fromJson(Map<String, dynamic> j) =>
      NoteItem((j['text'] as String?) ?? '', done: j['done'] == true);

  @override
  bool operator ==(Object other) =>
      other is NoteItem && other.text == text && other.done == done;

  @override
  int get hashCode => Object.hash(text, done);
}

class Note {
  Note({
    required this.id,
    this.clientId,
    this.title = '',
    this.body = '',
    this.items = const [],
    this.color,
    this.pinned = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? clientId;
  final String title;
  final String body;
  final List<NoteItem> items;
  final String? color;
  final bool pinned;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// A checklist note keeps its lines in [items] (and an empty body).
  bool get isChecklist => items.isNotEmpty;

  /// Nothing worth keeping: no title, no text and no item with text.
  bool get isEmpty => noteContentEmpty(title, body, items);

  /// The title, or else the first non-empty line of the text / the first item (for lists and the Today card).
  String get headline {
    final t = title.trim();
    if (t.isNotEmpty) return t;
    return firstLine(this);
  }

  Note copyWith({
    String? id,
    String? title,
    String? body,
    List<NoteItem>? items,
    String? color,
    bool clearColor = false,
    bool? pinned,
    DateTime? updatedAt,
  }) => Note(
    id: id ?? this.id,
    clientId: clientId,
    title: title ?? this.title,
    body: body ?? this.body,
    items: items ?? this.items,
    color: clearColor ? null : (color ?? this.color),
    pinned: pinned ?? this.pinned,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// The same shape the server sends, so a cached note parses back with [Note.fromJson].
  Map<String, dynamic> toJson() => {
    'id': id,
    'clientId': clientId,
    'title': title,
    'body': body,
    'items': [for (final i in items) i.toJson()],
    'color': color,
    'pinned': pinned,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory Note.fromJson(Map<String, dynamic> j) {
    DateTime date(Object? v) =>
        (v is String ? DateTime.tryParse(v)?.toLocal() : null) ??
        DateTime.now();
    final color = j['color'];
    return Note(
      id: j['id'] as String,
      clientId: j['clientId'] as String?,
      title: (j['title'] as String?) ?? '',
      body: (j['body'] as String?) ?? '',
      items: [
        for (final e in (j['items'] as List? ?? const []))
          NoteItem.fromJson(Map<String, dynamic>.from(e as Map)),
      ],
      color: kNoteColors.contains(color) ? color as String : null,
      pinned: j['pinned'] == true,
      createdAt: date(j['createdAt']),
      updatedAt: date(j['updatedAt']),
    );
  }
}

bool noteContentEmpty(String title, String body, List<NoteItem> items) =>
    title.trim().isEmpty &&
    body.trim().isEmpty &&
    items.every((i) => i.text.trim().isEmpty);

/// The first non-empty line of the text, or the first item with text ('' when there is none).
String firstLine(Note n) {
  if (n.isChecklist) {
    for (final i in n.items) {
      if (i.text.trim().isNotEmpty) return i.text.trim();
    }
    return '';
  }
  for (final l in n.body.split('\n')) {
    if (l.trim().isNotEmpty) return l.trim();
  }
  return '';
}

/// Pinned first, then the most recently edited.
List<Note> sortNotes(Iterable<Note> notes) {
  final list = notes.toList();
  list.sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    return b.updatedAt.compareTo(a.updatedAt);
  });
  return list;
}

/// Case-insensitive search over the title, the text and every item.
bool noteMatches(Note n, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (n.title.toLowerCase().contains(q)) return true;
  if (n.body.toLowerCase().contains(q)) return true;
  return n.items.any((i) => i.text.toLowerCase().contains(q));
}

/// Checklist on: every non-blank line of the text becomes an item.
List<NoteItem> linesToItems(String body) => [
  for (final l in body.split('\n'))
    if (l.trim().isNotEmpty) NoteItem(l.trim()),
];

/// Checklist off: the items go back to lines.
String itemsToLines(List<NoteItem> items) => [
  for (final i in items)
    if (i.text.trim().isNotEmpty) i.text,
].join('\n');

/// What "Share" sends: the title, a blank line, then the text or the list as ☐ / ☑ lines.
String noteShareText(Note n) {
  final content = n.isChecklist
      ? [
          for (final i in n.items)
            if (i.text.trim().isNotEmpty) '${i.done ? '☑' : '☐'} ${i.text}',
        ].join('\n')
      : n.body.trimRight();
  final title = n.title.trim();
  if (title.isEmpty) return content;
  if (content.isEmpty) return title;
  return '$title\n\n$content';
}

// ------------------------------------------------------------------ list options
/// How the notes list is ordered (pinned notes always come first).
enum NoteSort { edited, created, title }

/// The chips under the search field.
enum NoteFilter { all, pinned, checklists }

/// The date a note is grouped and ordered by for [sort].
DateTime noteSortDate(Note n, NoteSort sort) =>
    sort == NoteSort.created ? n.createdAt : n.updatedAt;

/// Pinned first, then by [sort]: newest edit / newest created / title A→Z.
List<Note> sortNotesBy(Iterable<Note> notes, NoteSort sort) {
  final list = notes.toList();
  list.sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    if (sort == NoteSort.title) {
      final c = a.headline.toLowerCase().compareTo(b.headline.toLowerCase());
      if (c != 0) return c;
      return b.updatedAt.compareTo(a.updatedAt);
    }
    return noteSortDate(b, sort).compareTo(noteSortDate(a, sort));
  });
  return list;
}

bool noteInFilter(Note n, NoteFilter f) => switch (f) {
  NoteFilter.all => true,
  NoteFilter.pinned => n.pinned,
  NoteFilter.checklists => n.isChecklist,
};

/// Words in the title, the text and the items.
int noteWordCount(Note n) {
  final all = [n.title, n.body, for (final i in n.items) i.text].join(' ');
  return all.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}

/// Characters (as the user sees them) in the title, the text and the items.
int noteCharCount(Note n) =>
    [n.title, n.body, for (final i in n.items) i.text].fold(
      0,
      // line breaks are not counted (the same as the web app)
      (sum, s) => sum + s.replaceAll(RegExp(r'[\r\n]'), '').characters.length,
    );

/// Ticked and total items of a checklist (items without text don't count).
({int done, int total}) checklistProgress(List<NoteItem> items) {
  var d = 0, t = 0;
  for (final i in items) {
    if (i.text.trim().isEmpty) continue;
    t++;
    if (i.done) d++;
  }
  return (done: d, total: t);
}

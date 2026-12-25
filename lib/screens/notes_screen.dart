import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../models/note.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'note_editor.dart';

void openNotes(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const NotesScreen()));

/// Opens the editor for note [id], or a new note when [id] is null.
Future<void> openNote(BuildContext context, {String? id}) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => NoteEditorScreen(noteId: id)));

/// Removes the note at once and offers "Undo" for [AppState.undoWindow].
void deleteNoteWithToast(Note n) {
  HapticFeedback.mediumImpact();
  appState.deleteNoteWithUndo(n, onError: (m) => showToast(m, error: true));
  showUndo(
    tr('Note deleted', 'নোট মুছে গেছে'),
    () => appState.undoDeleteNote(n),
  );
}

// ------------------------------------------------------------------ colours
/// Display name of a colour key (null = no colour).
String noteColorName(String? key) => switch (key) {
  'sky' => tr('Sky', 'আকাশি'),
  'aqua' => tr('Aqua', 'ফিরোজা'),
  'navy' => tr('Navy', 'গাঢ় নীল'),
  'amber' => tr('Amber', 'হলুদ'),
  'rose' => tr('Rose', 'গোলাপি'),
  'slate' => tr('Grey', 'ধূসর'),
  _ => tr('No colour', 'রং নেই'),
};

/// The swatch colour of a key, readable on the theme's surface.
Color noteAccent(String key, Brightness b) {
  final dark = b == Brightness.dark;
  return switch (key) {
    'sky' => AppColors.sky,
    'aqua' => AppColors.aqua,
    'navy' => dark ? darkScheme.tertiary : AppColors.navy,
    'amber' => AppColors.amber,
    'rose' => AppColors.danger(b),
    _ => AppColors.later(b),
  };
}

/// A card / editor background: the surface with a soft tint of the note's colour.
Color noteSurface(String? key, ColorScheme scheme) {
  final base = scheme.surfaceContainerLow;
  if (key == null) return base;
  final dark = scheme.brightness == Brightness.dark;
  final alpha = switch (key) {
    'aqua' => dark ? 0.16 : 0.40,
    'navy' => dark ? 0.20 : 0.10,
    'amber' => dark ? 0.16 : 0.14,
    _ => dark ? 0.18 : 0.14,
  };
  return Color.alphaBlend(
    noteAccent(key, scheme.brightness).withValues(alpha: alpha),
    base,
  );
}

// ------------------------------------------------------------------ list
/// "নোট": search, pinned and other notes in a two-column grid.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final all = appState.sortedNotes;
        final shown = [
          for (final x in all)
            if (noteMatches(x, _query)) x,
        ];
        final pinned = [
          for (final x in shown)
            if (x.pinned) x,
        ];
        final others = [
          for (final x in shown)
            if (!x.pinned) x,
        ];
        return Scaffold(
          appBar: AppBar(title: Text(tr('Notes', 'নোট'))),
          floatingActionButton: FloatingActionButton.extended(
            key: const ValueKey('add-note'),
            heroTag: 'note',
            onPressed: () => openNote(context),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('New note', 'নতুন নোট')),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (all.isEmpty)
                EmptyState(
                  icon: Icons.sticky_note_2_outlined,
                  title: tr('No notes yet', 'এখনো কোনো নোট নেই'),
                  message: tr(
                    'Shopping lists, Wi‑Fi names, important numbers — jot them down',
                    'বাজারের লিস্ট, ওয়াই-ফাই নাম, জরুরি নম্বর — লিখে রাখুন',
                  ),
                )
              else ...[
                TextField(
                  key: const ValueKey('notes-search'),
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: tr('Search notes', 'নোট খুঁজুন'),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: tr('Clear', 'মুছুন'),
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => setState(() {
                              _search.clear();
                              _query = '';
                            }),
                          ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 4),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                        tr('No notes found', 'কোনো নোট পাওয়া যায়নি'),
                      ),
                    ),
                  ),
                if (pinned.isNotEmpty) ...[
                  _label(tr('Pinned', 'পিন করা'), 'notes-pinned-label'),
                  _NoteGrid(notes: pinned),
                  if (others.isNotEmpty)
                    _label(tr('Others', 'অন্যান্য'), 'notes-others-label'),
                ] else
                  const SizedBox(height: 8),
                if (others.isNotEmpty) _NoteGrid(notes: others),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _label(String text, String key) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Text(
      text,
      key: ValueKey(key),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// Cards in columns (two on phones), filled left-right so the newest come first in reading order.
class _NoteGrid extends StatelessWidget {
  const _NoteGrid({required this.notes});
  final List<Note> notes;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth >= 600 ? 3 : 2;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var col = 0; col < cols; col++) ...[
            if (col > 0) const SizedBox(width: 10),
            Expanded(
              child: Column(
                children: [
                  for (var i = col; i < notes.length; i += cols)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NoteCard(note: notes[i]),
                    ),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class NoteCard extends StatelessWidget {
  const NoteCard({super.key, required this.note});
  final Note note;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final title = note.title.trim();
    final muted = scheme.onSurfaceVariant;
    final items = [
      for (final i in note.items)
        if (i.text.trim().isNotEmpty) i,
    ];
    return Material(
      color: noteSurface(note.color, scheme),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: note.color == null
              ? scheme.outlineVariant
              : noteAccent(
                  note.color!,
                  scheme.brightness,
                ).withValues(alpha: 0.45),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('note-${note.id}'),
        onTap: () => openNote(context, id: note.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(right: note.pinned ? 18 : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (title.isNotEmpty)
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    if (title.isNotEmpty &&
                        (items.isNotEmpty || note.body.trim().isNotEmpty))
                      const SizedBox(height: 6),
                    if (note.isChecklist) ...[
                      for (final i in items.take(5))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(
                                  i.done
                                      ? Icons.check_box_rounded
                                      : Icons.check_box_outline_blank_rounded,
                                  size: 16,
                                  color: i.done ? muted : scheme.onSurface,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  i.text,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodySmall?.copyWith(
                                    color: i.done ? muted : null,
                                    decoration: i.done
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (items.length > 5)
                        Text(
                          tr(
                            '+${items.length - 5} more',
                            'আরও ${n(items.length - 5)}টি',
                          ),
                          style: text.bodySmall?.copyWith(color: muted),
                        ),
                    ] else if (note.body.trim().isNotEmpty)
                      Text(
                        note.body.trim(),
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                  ],
                ),
              ),
              if (note.pinned)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Icon(
                    Icons.push_pin_rounded,
                    key: ValueKey('note-pinned-${note.id}'),
                    size: 16,
                    color: muted,
                    semanticLabel: tr('Pinned', 'পিন করা'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Today card
/// Today's "Pinned notes" card: up to three pinned notes and a link to all of them. Hidden when nothing is pinned.
class PinnedNotesCard extends StatelessWidget {
  const PinnedNotesCard({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appState,
    builder: (context, _) {
      final pinned = [
        for (final x in appState.sortedNotes)
          if (x.pinned) x,
      ];
      if (pinned.isEmpty) return const SizedBox.shrink();
      final scheme = Theme.of(context).colorScheme;
      final b = Theme.of(context).brightness;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Material(
          key: const ValueKey('pinned-notes-card'),
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.done(b).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.push_pin_rounded,
                        size: 20,
                        color: AppColors.done(b),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tr('Pinned notes', 'পিন করা নোট'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('pinned-notes-all'),
                      onPressed: () => openNotes(context),
                      child: Text(tr('All notes', 'সব নোট')),
                    ),
                  ],
                ),
                for (final x in pinned.take(3))
                  InkWell(
                    key: ValueKey('pinned-note-${x.id}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => openNote(context, id: x.id),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(46, 6, 8, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              x.headline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

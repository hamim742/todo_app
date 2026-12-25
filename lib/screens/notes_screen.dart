import 'dart:async';

import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../models/note.dart';
import '../services/app_links.dart' show shareText;
import '../theme.dart';
import '../utils/note_time.dart';
import 'note_editor.dart';

void openNotes(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const NotesScreen()));

/// Opens the editor for note [id], or a new note (optionally from a [template]) when [id] is null.
Future<void> openNote(
  BuildContext context, {
  String? id,
  NoteTemplate? template,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => NoteEditorScreen(noteId: id, template: template),
  ),
);

/// Removes the note at once and offers "Undo" for [AppState.undoWindow].
void deleteNoteWithToast(Note n) {
  HapticFeedback.mediumImpact();
  appState.deleteNoteWithUndo(n, onError: (m) => showToast(m, error: true));
  showUndo(
    tr('Note deleted', 'নোট মুছে গেছে'),
    () => appState.undoDeleteNote(n),
  );
}

/// Copies the note (as it would be shared) to the clipboard.
Future<void> copyNote(Note n) async {
  final text = noteShareText(n);
  if (text.trim().isEmpty) return;
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } catch (_) {
    showToast(tr("Couldn't copy", 'কপি করা গেল না'), error: true);
    return;
  }
  showToast(tr('Copied', 'কপি হয়েছে'));
}

/// Opens the share sheet with the note's text.
Future<void> shareNote(Note n) async {
  final text = noteShareText(n);
  if (text.trim().isEmpty) return;
  if (!await shareText(text)) {
    showToast(tr("Couldn't open sharing", 'শেয়ার করা গেল না'), error: true);
  }
}

// ------------------------------------------------------------------ templates
/// "Quick start" notes on the empty screen.
enum NoteTemplate {
  shopping(Icons.shopping_basket_outlined, checklist: true),
  meeting(Icons.groups_outlined),
  ideas(Icons.lightbulb_outline_rounded);

  const NoteTemplate(this.icon, {this.checklist = false});
  final IconData icon;
  final bool checklist;

  String get title => switch (this) {
    shopping => tr('Shopping list', 'বাজারের লিস্ট'),
    meeting => tr('Meeting notes', 'মিটিং নোট'),
    ideas => tr('Ideas', 'আইডিয়া'),
  };
}

// ------------------------------------------------------------------ colours
/// Display name of a colour key (null = no colour).
String noteColorName(String? key) => switch (key) {
  'sky' => tr('Sky', 'আকাশি'),
  'aqua' => tr('Aqua', 'হালকা নীল'),
  'navy' => tr('Navy', 'গাঢ় নীল'),
  'amber' => tr('Amber', 'হলুদ'),
  'rose' => tr('Rose', 'গোলাপি'),
  'slate' => tr('Grey', 'ধূসর'),
  _ => tr('No colour', 'কোনো রং নয়'),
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

/// A card / editor background: [base] (the default surface) with a soft tint of the note's colour.
Color noteSurface(String? key, ColorScheme scheme, {Color? base}) {
  final under = base ?? scheme.surfaceContainerLow;
  if (key == null) return under;
  final dark = scheme.brightness == Brightness.dark;
  final alpha = switch (key) {
    'aqua' => dark ? 0.16 : 0.40,
    'navy' => dark ? 0.20 : 0.10,
    'amber' => dark ? 0.16 : 0.14,
    _ => dark ? 0.18 : 0.14,
  };
  return Color.alphaBlend(
    noteAccent(key, scheme.brightness).withValues(alpha: alpha),
    under,
  );
}

/// "রং": no colour plus the six soft tints. Returns the key, 'none', or null when dismissed.
Future<String?> showNoteColorSheet(BuildContext context, String? selected) =>
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => _ColorSheet(selected: selected),
    );

class _ColorSheet extends StatelessWidget {
  const _ColorSheet({required this.selected});
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget swatch(String? key) {
      final on = key == selected;
      final fill = key == null
          ? scheme.surfaceContainerLow
          : noteSurface(key, scheme);
      final ring = key == null
          ? scheme.outline
          : noteAccent(key, scheme.brightness);
      return Tooltip(
        message: noteColorName(key),
        child: Semantics(
          button: true,
          selected: on,
          label: noteColorName(key),
          child: InkResponse(
            key: ValueKey('note-color-${key ?? 'none'}'),
            onTap: () => Navigator.of(context).pop(key ?? 'none'),
            radius: 28,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: Border.all(color: ring, width: on ? 3 : 1.5),
              ),
              child: on
                  ? Icon(Icons.check_rounded, color: scheme.onSurface)
                  : (key == null
                        ? Icon(
                            Icons.format_color_reset_outlined,
                            size: 20,
                            color: scheme.onSurfaceVariant,
                          )
                        : null),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Colour', 'রং'),
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [swatch(null), for (final k in kNoteColors) swatch(k)],
            ),
          ],
        ),
      ),
    );
  }
}

/// Long-press on a card or row: pin, colour, copy, share, delete.
Future<void> showNoteActions(BuildContext context, Note n) async {
  HapticFeedback.selectionClick();
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      Widget tile(
        String key,
        IconData icon,
        String label, {
        bool danger = false,
      }) {
        final color = danger ? scheme.error : null;
        return ListTile(
          key: ValueKey('note-action-$key'),
          leading: Icon(icon, color: color),
          title: Text(label, style: TextStyle(color: color)),
          onTap: () => Navigator.of(ctx).pop(key),
        );
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                n.headline,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            tile(
              'pin',
              n.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
              n.pinned ? tr('Unpin', 'পিন সরান') : tr('Pin', 'পিন করুন'),
            ),
            tile('color', Icons.palette_outlined, tr('Colour', 'রং')),
            tile('copy', Icons.copy_rounded, tr('Copy', 'কপি করুন')),
            tile('share', Icons.share_rounded, tr('Share', 'শেয়ার')),
            tile(
              'delete',
              Icons.delete_outline_rounded,
              tr('Delete note', 'নোট মুছুন'),
              danger: true,
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'pin':
      appState.updateNote(n.id, pinned: !n.pinned);
    case 'color':
      final picked = await showNoteColorSheet(context, n.color);
      if (picked == null) return;
      appState.updateNote(
        n.id,
        color: picked == 'none' ? null : picked,
        clearColor: picked == 'none',
      );
    case 'copy':
      await copyNote(n);
    case 'share':
      await shareNote(n);
    case 'delete':
      deleteNoteWithToast(n);
  }
}

// ------------------------------------------------------------------ list
const kNotesViewKey = 'notes.view';
const kNotesSortKey = 'notes.sort';

/// "নোট": search, filters, sections by date, grid or list.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final _search = TextEditingController();
  String _query = '';
  bool _grid = true;
  NoteSort _sort = NoteSort.edited;
  NoteFilter _filter = NoteFilter.all;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    // "5 min ago" stays true while the screen is open
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _grid = p.getString(kNotesViewKey) != 'list';
      _sort =
          NoteSort.values
              .where((s) => s.name == p.getString(kNotesSortKey))
              .firstOrNull ??
          NoteSort.edited;
    });
  }

  Future<void> _setView(bool grid) async {
    HapticFeedback.selectionClick();
    setState(() => _grid = grid);
    final p = await SharedPreferences.getInstance();
    await p.setString(kNotesViewKey, grid ? 'grid' : 'list');
  }

  Future<void> _setSort(NoteSort s) async {
    setState(() => _sort = s);
    final p = await SharedPreferences.getInstance();
    await p.setString(kNotesSortKey, s.name);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _search.dispose();
    super.dispose();
  }

  static String _sortLabel(NoteSort s) => switch (s) {
    NoteSort.edited => tr('Last edited', 'শেষ সম্পাদনা'),
    NoteSort.created => tr('Date created', 'তৈরির সময়'),
    NoteSort.title => tr('By title', 'শিরোনাম অনুযায়ী'),
  };

  static String _filterLabel(NoteFilter f) => switch (f) {
    NoteFilter.all => tr('All', 'সব'),
    NoteFilter.pinned => tr('Pinned', 'পিন করা'),
    NoteFilter.checklists => tr('Checklists', 'চেকলিস্ট'),
  };

  String _subtitle(int total, int pinned) {
    final notes = tr(
      '$total ${total == 1 ? 'note' : 'notes'}',
      '${n(total)}টি নোট',
    );
    if (pinned == 0) return notes;
    return '$notes · ${tr('$pinned pinned', '${n(pinned)}টি পিন করা')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final text = Theme.of(context).textTheme;
        final now = notesClock();
        final all = appState.notes;
        final pinnedCount = all.where((x) => x.pinned).length;
        final shown = sortNotesBy([
          for (final x in all)
            if (noteMatches(x, _query) && noteInFilter(x, _filter)) x,
        ], _sort);
        final sections = groupNotes(shown, _sort, now);
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tr('Notes', 'নোট')),
                if (all.isNotEmpty)
                  Text(
                    _subtitle(all.length, pinnedCount),
                    key: const ValueKey('notes-subtitle'),
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            actions: [
              if (all.isNotEmpty) ...[
                IconButton(
                  key: const ValueKey('notes-view-toggle'),
                  tooltip: _grid ? tr('List', 'তালিকা') : tr('Grid', 'গ্রিড'),
                  icon: Icon(
                    _grid
                        ? Icons.view_agenda_outlined
                        : Icons.grid_view_rounded,
                  ),
                  onPressed: () => _setView(!_grid),
                ),
                PopupMenuButton<NoteSort>(
                  key: const ValueKey('notes-sort'),
                  tooltip: tr('Sort', 'সাজান'),
                  icon: const Icon(Icons.sort_rounded),
                  initialValue: _sort,
                  onSelected: _setSort,
                  itemBuilder: (_) => [
                    for (final s in NoteSort.values)
                      CheckedPopupMenuItem<NoteSort>(
                        key: ValueKey('notes-sort-${s.name}'),
                        value: s,
                        checked: s == _sort,
                        child: Text(_sortLabel(s)),
                      ),
                  ],
                ),
              ],
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            key: const ValueKey('add-note'),
            heroTag: 'note',
            onPressed: () => openNote(context),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('New note', 'নতুন নোট')),
          ),
          body: all.isEmpty
              ? _EmptyNotes(onTemplate: (t) => openNote(context, template: t))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                  children: [
                    _searchField(scheme),
                    const SizedBox(height: 8),
                    _filters(),
                    if (shown.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 48, 16, 16),
                        child: Column(
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 40,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _query.trim().isEmpty
                                  ? tr(
                                      'Nothing here yet',
                                      'এখানে এখনো কিছু নেই',
                                    )
                                  : tr(
                                      'No notes match “${_query.trim()}”',
                                      '“${_query.trim()}” — কোনো নোট মেলেনি',
                                    ),
                              key: const ValueKey('notes-no-match'),
                              textAlign: TextAlign.center,
                              style: text.bodyLarge?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    for (final s in sections) ...[
                      _SectionHeader(section: s),
                      if (_grid)
                        _NoteGrid(notes: s.notes, now: now)
                      else
                        for (final x in s.notes)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: NoteRow(note: x, now: now),
                          ),
                    ],
                  ],
                ),
        );
      },
    );
  }

  Widget _searchField(ColorScheme scheme) {
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide.none,
    );
    return TextField(
      key: const ValueKey('notes-search'),
      controller: _search,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: pill,
        enabledBorder: pill,
        focusedBorder: pill,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        prefixIcon: const Icon(Icons.search_rounded),
        hintText: tr('Search notes', 'নোট খুঁজুন'),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                key: const ValueKey('notes-search-clear'),
                tooltip: tr('Clear', 'মুছুন'),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() {
                  _search.clear();
                  _query = '';
                }),
              ),
      ),
      onChanged: (v) => setState(() => _query = v),
    );
  }

  Widget _filters() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final f in NoteFilter.values)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              key: ValueKey('notes-filter-${f.name}'),
              label: Text(_filterLabel(f)),
              selected: _filter == f,
              showCheckmark: false,
              onSelected: (_) {
                HapticFeedback.selectionClick();
                setState(() => _filter = f);
              },
            ),
          ),
      ],
    ),
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.section});
  final NoteSection section;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      key: ValueKey('notes-section-${section.key}'),
      padding: const EdgeInsets.fromLTRB(6, 18, 6, 10),
      child: Row(
        children: [
          if (section.key == 'pinned') ...[
            Icon(Icons.push_pin_rounded, size: 15, color: scheme.primary),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              section.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              n(section.notes.length),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cards in columns (two on phones, three from 600dp), filled left-right so reading order follows the sort.
/// Each card spans its column's full width.
class _NoteGrid extends StatelessWidget {
  const _NoteGrid({required this.notes, required this.now});
  final List<Note> notes;
  final DateTime now;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth >= 600 ? 3 : 2;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var col = 0; col < cols; col++) ...[
            if (col > 0) const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = col; i < notes.length; i += cols)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: NoteCard(note: notes[i], now: now),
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

/// What a card or row shows as its heading and preview: the title, or (without one) the first line in bold.
({String heading, String preview}) _headingAndPreview(Note note) {
  final title = note.title.trim();
  if (title.isNotEmpty || note.isChecklist) {
    return (heading: title, preview: note.body.trim());
  }
  final lines = note.body.trim().split('\n');
  return (
    heading: lines.first.trim(),
    preview: lines.skip(1).join('\n').trim(),
  );
}

class _ProgressPill extends StatelessWidget {
  const _ProgressPill({required this.note});
  final Note note;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = checklistProgress(note.items);
    final complete = p.total > 0 && p.done == p.total;
    final (bg, fg) = complete
        ? AppColors.softPill(scheme.brightness)
        : (scheme.surfaceContainerHighest, scheme.onSurfaceVariant);
    return Semantics(
      label: tr(
        '${p.done} of ${p.total} done',
        '${n(p.total)}টির ${n(p.done)}টি সম্পন্ন',
      ),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.checklist_rounded, size: 12, color: fg),
            const SizedBox(width: 3),
            Text(
              '${n(p.done)}/${n(p.total)}',
              key: ValueKey('note-progress-${note.id}'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NoteCard extends StatelessWidget {
  const NoteCard({super.key, required this.note, required this.now});
  final Note note;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final hp = _headingAndPreview(note);
    final items = [
      for (final i in note.items)
        if (i.text.trim().isNotEmpty) i,
    ];
    return Material(
      key: ValueKey('note-card-${note.id}'),
      color: noteSurface(note.color, scheme),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: note.color == null
              ? scheme.outlineVariant.withValues(alpha: 0.8)
              : noteAccent(
                  note.color!,
                  scheme.brightness,
                ).withValues(alpha: 0.40),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('note-${note.id}'),
        onTap: () => openNote(context, id: note.id),
        onLongPress: () => showNoteActions(context, note),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hp.heading.isNotEmpty)
                Text(
                  hp.heading,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                    color: scheme.onSurface,
                  ),
                ),
              if (hp.heading.isNotEmpty &&
                  (items.isNotEmpty || hp.preview.isNotEmpty))
                const SizedBox(height: 6),
              if (note.isChecklist) ...[
                for (final i in items.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            i.done
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 17,
                            color: i.done ? muted : scheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            i.text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              color: i.done ? muted : scheme.onSurface,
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
                      '+${n(items.length - 5)} আরও',
                    ),
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
              ] else if (hp.preview.isNotEmpty)
                Text(
                  hp.preview,
                  maxLines: 8,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: scheme.onSurface.withValues(alpha: 0.85),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 13, color: muted),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      noteRelativeTime(note.updatedAt, now),
                      key: ValueKey('note-time-${note.id}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                  if (note.isChecklist) ...[
                    const SizedBox(width: 4),
                    _ProgressPill(note: note),
                  ],
                  if (note.pinned) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.push_pin_rounded,
                      key: ValueKey('note-pinned-${note.id}'),
                      size: 14,
                      color: muted,
                      semanticLabel: tr('Pinned', 'পিন করা'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A full-width row of the list view.
class NoteRow extends StatelessWidget {
  const NoteRow({super.key, required this.note, required this.now});
  final Note note;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final hp = _headingAndPreview(note);
    final preview = note.isChecklist
        ? [
            for (final i in note.items)
              if (i.text.trim().isNotEmpty) '${i.done ? '☑' : '☐'} ${i.text}',
          ].join('   ')
        : hp.preview;
    return Material(
      key: ValueKey('note-row-${note.id}'),
      color: noteSurface(note.color, scheme),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('note-${note.id}'),
        onTap: () => openNote(context, id: note.id),
        onLongPress: () => showNoteActions(context, note),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (note.color != null)
                Container(
                  key: ValueKey('note-accent-${note.id}'),
                  width: 4,
                  color: noteAccent(note.color!, scheme.brightness),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              hp.heading.isEmpty ? note.headline : hp.heading,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            noteRelativeTime(note.updatedAt, now),
                            key: ValueKey('note-time-${note.id}'),
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                      if (preview.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: muted,
                          ),
                        ),
                      ],
                      if (note.pinned || note.isChecklist) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (note.pinned)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Icon(
                                  Icons.push_pin_rounded,
                                  key: ValueKey('note-pinned-${note.id}'),
                                  size: 14,
                                  color: muted,
                                  semanticLabel: tr('Pinned', 'পিন করা'),
                                ),
                              ),
                            if (note.isChecklist) _ProgressPill(note: note),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// No notes at all: a friendly start with three templates.
class _EmptyNotes extends StatelessWidget {
  const _EmptyNotes({required this.onTemplate});
  final void Function(NoteTemplate) onTemplate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 48, 28, 96),
      children: [
        Center(
          child: Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Icon(
              Icons.sticky_note_2_rounded,
              size: 48,
              color: scheme.primary,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          tr('No notes yet', 'এখনো কোনো নোট নেই'),
          textAlign: TextAlign.center,
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          tr(
            'Shopping lists, Wi‑Fi names, important numbers — jot them down',
            'বাজারের লিস্ট, ওয়াই-ফাই নাম, জরুরি নম্বর — লিখে রাখুন',
          ),
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 32),
        Text(
          tr('Quick start', 'দ্রুত শুরু করুন'),
          textAlign: TextAlign.center,
          style: text.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in NoteTemplate.values)
              ActionChip(
                key: ValueKey('note-template-${t.name}'),
                avatar: Icon(t.icon, size: 18),
                label: Text(t.title),
                onPressed: () => onTemplate(t),
              ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Today card
/// Today's "Pinned notes" card: up to three pinned notes and a link to all of them. Hidden when nothing is pinned.
class PinnedNotesCard extends StatefulWidget {
  const PinnedNotesCard({super.key});

  @override
  State<PinnedNotesCard> createState() => _PinnedNotesCardState();
}

class _PinnedNotesCardState extends State<PinnedNotesCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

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
      final now = notesClock();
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
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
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
                            const SizedBox(width: 8),
                            Text(
                              noteRelativeTime(x.updatedAt, now),
                              key: ValueKey('pinned-note-time-${x.id}'),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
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

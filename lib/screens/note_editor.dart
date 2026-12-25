import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart'
    show HapticFeedback, KeyDownEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../models/note.dart';
import '../services/speech_service.dart';
import '../theme.dart';
import '../utils/note_time.dart';
import 'notes_screen.dart';
import 'task_form.dart';

/// How long the editor waits after the last keystroke before it saves.
const noteAutosaveDelay = Duration(milliseconds: 1500);

/// One checklist line being edited.
class _Row {
  _Row(String text, {this.done = false})
    : text = TextEditingController(text: text);
  final TextEditingController text;
  final FocusNode focus = FocusNode();
  bool done;

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

/// Full-screen note editor. Saves by itself: [noteAutosaveDelay] after typing stops and at once when leaving. A new
/// note is created only once it has content; an existing note emptied completely is deleted on leaving (with Undo).
class NoteEditorScreen extends StatefulWidget {
  const NoteEditorScreen({super.key, this.noteId, this.template, this.speech});

  /// The note to edit; null starts a new one.
  final String? noteId;

  /// A new note started from "Quick start" (title filled in; a shopping list starts as a checklist).
  final NoteTemplate? template;

  /// Injected in tests; otherwise [speechServiceFactory] builds the real recogniser.
  final SpeechService? speech;

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen>
    with WidgetsBindingObserver {
  String? _id;
  late final TextEditingController _title;
  late final TextEditingController _body;
  final _bodyFocus = FocusNode();
  final List<_Row> _rows = [];
  bool _checklist = false;
  String? _color;
  bool _pinned = false;
  Timer? _debounce;
  bool _left = false;
  Timer? _tick;

  /// The title a template filled in: on its own it doesn't count as content.
  String? _templateTitle;

  SpeechService? _speech;
  bool _listening = false;
  bool _micStarting = false;
  String _partial = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final note = widget.noteId == null
        ? null
        : appState.noteById(widget.noteId!);
    _id = note?.id;
    _title = TextEditingController(text: note?.title ?? '');
    _body = TextEditingController(text: note?.body ?? '');
    _color = note?.color;
    _pinned = note?.pinned ?? false;
    if (note != null && note.isChecklist) {
      _checklist = true;
      for (final i in note.items) {
        _rows.add(_Row(i.text, done: i.done));
      }
    }
    final t = widget.template;
    if (note == null && t != null) {
      _templateTitle = t.title;
      _title.text = t.title;
      if (t.checklist) {
        _checklist = true;
        _rows.add(_Row(''));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        (_rows.isNotEmpty ? _rows.first.focus : _bodyFocus).requestFocus();
      });
    }
    _lastSeen = _signature();
    _title.addListener(_changed);
    _body.addListener(_changed);
    // "Edited 5 min ago" stays true while the note is open
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _tick?.cancel();
    if (_listening) _speech?.cancel();
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // the app may be closed from the background: keep what was typed
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (!_left) _save();
    }
  }

  // ------------------------------------------------------------------ saving
  String _lastSeen = '';

  /// Any edit: save once typing stops.
  void _changed() {
    final now = _signature();
    if (now == _lastSeen) return; // selection / focus only
    _lastSeen = now;
    _debounce?.cancel();
    _debounce = Timer(noteAutosaveDelay, _save);
    if (mounted) setState(() {}); // "Saving…", word count
  }

  /// Nothing to keep yet: empty, or a template whose title alone was left untouched.
  bool _emptyForSave(Note d) {
    if (d.isEmpty) return true;
    return _id == null &&
        _templateTitle != null &&
        d.title == _templateTitle!.trim() &&
        d.body.trim().isEmpty &&
        d.items.every((i) => i.text.trim().isEmpty);
  }

  String _signature() =>
      '${_title.text}\u0000${_body.text}\u0000$_checklist\u0000${[for (final r in _rows) '${r.done}${r.text.text}'].join('\u0001')}';

  List<NoteItem> _items() => [
    for (final r in _rows)
      if (r.text.text.trim().isNotEmpty) NoteItem(r.text.text, done: r.done),
  ];

  /// The editor's content as a note (for sharing before it was saved).
  Note _draft() => Note(
    id: _id ?? '',
    title: _title.text.trim(),
    body: _checklist ? '' : _body.text,
    items: _checklist ? _items() : const [],
    color: _color,
    pinned: _pinned,
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  void _save({bool leaving = false}) {
    final wasWaiting = _debounce != null;
    _debounce?.cancel();
    _debounce = null;
    if (wasWaiting && mounted && !leaving) setState(() {});
    final d = _draft();
    final empty = d.isEmpty;
    if (_id == null) {
      // a new note is created only once it has content
      if (_emptyForSave(d)) return;
      _templateTitle = null;
      _id = appState.addNote(
        title: d.title,
        body: d.body,
        items: d.items,
        color: d.color,
        pinned: d.pinned,
      );
      if (mounted && !leaving) setState(() {});
      return;
    }
    final cur = appState.noteById(_id!);
    if (cur == null) return; // deleted meanwhile
    if (empty) {
      // emptied completely: leaving deletes it (Undo brings back the last saved text)
      if (leaving) deleteNoteWithToast(cur);
      return;
    }
    final titleChanged = cur.title != d.title;
    final bodyChanged = cur.body != d.body;
    final itemsChanged = !listEquals(cur.items, d.items);
    final colorChanged = cur.color != d.color;
    final pinChanged = cur.pinned != d.pinned;
    if (!titleChanged &&
        !bodyChanged &&
        !itemsChanged &&
        !colorChanged &&
        !pinChanged) {
      return;
    }
    appState.updateNote(
      _id!,
      title: titleChanged ? d.title : null,
      body: bodyChanged ? d.body : null,
      items: itemsChanged ? d.items : null,
      color: colorChanged ? d.color : null,
      clearColor: colorChanged && d.color == null,
      pinned: pinChanged ? d.pinned : null,
    );
  }

  /// Back (app bar or system): save now; an empty new note is simply dropped.
  void _finish() {
    if (_left) return;
    _left = true;
    if (_listening) {
      _speech?.cancel();
      _listening = false;
    }
    _save(leaving: true);
  }

  // ------------------------------------------------------------------ actions
  void _togglePin() {
    HapticFeedback.selectionClick();
    setState(() => _pinned = !_pinned);
    _save();
  }

  Future<void> _pickColor() async {
    final picked = await showNoteColorSheet(context, _color);
    if (picked == null || !mounted) return;
    setState(() => _color = picked == 'none' ? null : picked);
    _save();
  }

  void _toggleChecklist() {
    setState(() {
      if (_checklist) {
        _body.text = itemsToLines([
          for (final r in _rows) NoteItem(r.text.text, done: r.done),
        ]);
        final gone = List.of(_rows);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (final r in gone) {
            r.dispose();
          }
        });
        _rows.clear();
        _checklist = false;
      } else {
        final items = linesToItems(_body.text);
        _rows.addAll([
          for (final i in items.take(kNoteItemsMax))
            _Row(_clip(i.text, kNoteItemMax)),
        ]);
        if (_rows.isEmpty) _rows.add(_Row(''));
        _checklist = true;
        _body.text = '';
      }
    });
    _changed();
    if (_checklist && _rows.length == 1 && _rows.first.text.text.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _rows.isNotEmpty) _rows.first.focus.requestFocus();
      });
    }
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);

  void _addRow({int? after, String text = ''}) {
    if (_rows.length >= kNoteItemsMax) return;
    final row = _Row(_clip(text, kNoteItemMax));
    setState(() {
      if (after == null || after >= _rows.length - 1) {
        _rows.add(row);
      } else {
        _rows.insert(after + 1, row);
      }
    });
    _changed();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rows.contains(row)) row.focus.requestFocus();
    });
  }

  void _removeRow(_Row row) {
    final i = _rows.indexOf(row);
    if (i < 0) return;
    setState(() => _rows.removeAt(i));
    _changed();
    final prev = i > 0 ? _rows[i - 1] : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      row.dispose();
      if (mounted && prev != null && _rows.contains(prev)) {
        prev.focus.requestFocus();
        prev.text.selection = TextSelection.collapsed(
          offset: prev.text.text.length,
        );
      }
    });
  }

  /// "Make a task": the task form with the title (or the first line) filled in.
  Future<void> _makeTask() async {
    _save();
    final d = _draft();
    final name = d.title.isNotEmpty ? d.title : firstLine(d);
    await showTaskForm(context, initialTitle: name);
  }

  Future<void> _share() async {
    _save();
    await shareNote(_draft());
  }

  Future<void> _copy() async {
    _save();
    await copyNote(_draft());
  }

  /// "নোটের তথ্য": when it was made and last edited, words, characters, checklist progress.
  Future<void> _info() async {
    _save();
    final d = _draft();
    final saved = _id == null ? null : appState.noteById(_id!);
    final p = checklistProgress(d.items);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        final text = Theme.of(ctx).textTheme;
        Widget row(String key, IconData icon, String label, String value) =>
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: text.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          value,
                          key: ValueKey('note-info-$key'),
                          style: text.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Note info', 'নোটের তথ্য'),
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                if (saved != null) ...[
                  row(
                    'created',
                    Icons.add_circle_outline_rounded,
                    tr('Created', 'তৈরি'),
                    noteFullTime(saved.createdAt),
                  ),
                  row(
                    'edited',
                    Icons.edit_outlined,
                    tr('Last edited', 'শেষ সম্পাদনা'),
                    noteFullTime(saved.updatedAt),
                  ),
                ],
                row(
                  'words',
                  Icons.notes_rounded,
                  tr('Words', 'শব্দ'),
                  n(noteWordCount(d)),
                ),
                row(
                  'chars',
                  Icons.text_fields_rounded,
                  tr('Characters', 'অক্ষর'),
                  n(noteCharCount(d)),
                ),
                if (_checklist)
                  row(
                    'checklist',
                    Icons.checklist_rounded,
                    tr('Checklist', 'চেকলিস্ট'),
                    tr(
                      '${p.done}/${p.total} done',
                      '${n(p.done)}/${n(p.total)} সম্পন্ন',
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _delete() {
    final cur = _id == null ? null : appState.noteById(_id!);
    _left = true;
    _debounce?.cancel();
    if (_listening) {
      _speech?.cancel();
      _listening = false;
    }
    if (cur != null) {
      _save(); // Undo brings back the latest text
      deleteNoteWithToast(appState.noteById(_id!) ?? cur);
    }
    Navigator.of(context).pop();
  }

  // ------------------------------------------------------------------ dictation
  Future<void> _toggleMic() async {
    final s = _speech ??= widget.speech ?? speechServiceFactory();
    if (_listening) {
      await s.stop();
      return;
    }
    if (_micStarting) return;
    setState(() => _micStarting = true);
    try {
      final init = await s.initialize();
      if (!mounted) return;
      if (init == SpeechInit.permissionDenied) {
        showToast(
          tr(
            'Allow the microphone to dictate. If you chose “Don’t ask again”, turn it on in '
                'Settings → Apps → Gochano Life → Permissions → Microphone.',
            'বলে লিখতে মাইক্রোফোনের অনুমতি দিন। “আর জিজ্ঞেস করবেন না” বেছে থাকলে '
                'Settings → Apps → Gochano Life → Permissions → Microphone থেকে চালু করুন।',
          ),
          error: true,
        );
        return;
      }
      if (init == SpeechInit.unavailable) {
        showToast(
          tr(
            'Voice input isn’t available. Use the microphone on your keyboard instead.',
            'ভয়েস ইনপুট পাওয়া যাচ্ছে না। কিবোর্ডের মাইক্রোফোন দিয়ে বলুন।',
          ),
          error: true,
        );
        return;
      }
      final locales = await s.localeIds();
      if (!mounted) return;
      final lang = appState.voiceLanguage;
      final id =
          pickSpeechLocale(lang, locales) ?? (lang == 'bn' ? 'bn_BD' : 'en_US');
      setState(() {
        _listening = true;
        _partial = '';
      });
      HapticFeedback.lightImpact();
      await s.startListening(
        localeId: id,
        onResult: _onSpeech,
        onIssue: _onSpeechIssue,
        onDone: () => _endListening(keepPartial: true),
      );
    } catch (_) {
      if (mounted) _endListening();
    } finally {
      if (mounted) setState(() => _micStarting = false);
    }
  }

  void _onSpeech(String text, bool isFinal) {
    if (!mounted || !_listening) return;
    if (isFinal) {
      _partial = text;
      _endListening(keepPartial: true);
    } else {
      setState(() => _partial = text);
    }
  }

  void _onSpeechIssue(SpeechIssue issue, String raw) {
    if (!mounted || !_listening) return;
    final heard = _partial.trim().isNotEmpty;
    _endListening(keepPartial: true);
    if (heard) return;
    final msg = switch (issue) {
      SpeechIssue.noSpeech || SpeechIssue.client => tr(
        'Didn’t hear anything. Tap the mic and speak.',
        'কিছু শুনতে পাইনি। মাইকে চেপে কথা বলুন।',
      ),
      SpeechIssue.permission => tr(
        'Microphone permission needed',
        'মাইক্রোফোনের অনুমতি দরকার',
      ),
      SpeechIssue.languageUnavailable => tr(
        'Bangla voice isn’t available on this phone. Use your keyboard’s 🎤 instead.',
        'এই ফোনে বাংলা ভয়েস নেই। কিবোর্ডের 🎤 দিয়ে বলুন।',
      ),
      SpeechIssue.network => tr(
        'The speech service needs an internet connection. Check your connection and try again.',
        'ভয়েস সার্ভিসের জন্য ইন্টারনেট লাগবে। নেট কানেকশন দেখে আবার চেষ্টা করুন।',
      ),
      _ => tr(
        'Something went wrong with voice input. Please try again.',
        'ভয়েস ইনপুটে সমস্যা হয়েছে। আবার চেষ্টা করুন।',
      ),
    };
    showToast(msg, error: issue != SpeechIssue.noSpeech);
  }

  void _endListening({bool keepPartial = false}) {
    if (!_listening) return;
    final spoken = keepPartial ? _partial.trim() : '';
    setState(() {
      _listening = false;
      _partial = '';
    });
    if (spoken.isNotEmpty) _appendSpoken(spoken);
  }

  /// Dictated text goes to the end of the note (a new item in a checklist).
  void _appendSpoken(String text) {
    if (_checklist) {
      final last = _rows.isEmpty ? null : _rows.last;
      if (last != null && last.text.text.trim().isEmpty) {
        last.text.text = _clip(text, kNoteItemMax);
        setState(() {});
        _changed();
      } else {
        _addRow(text: text);
      }
      return;
    }
    final b = _body.text;
    final sep = b.isEmpty || b.endsWith('\n') || b.endsWith(' ') ? '' : ' ';
    final next = _clip('$b$sep$text', kNoteBodyMax);
    _body.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  // ------------------------------------------------------------------ UI
  static const _plain = InputDecoration(
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    disabledBorder: InputBorder.none,
    errorBorder: InputBorder.none,
    focusedErrorBorder: InputBorder.none,
    filled: false,
    isDense: true,
    counterText: '',
    contentPadding: EdgeInsets.symmetric(vertical: 6),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = noteSurface(_color, scheme, base: scheme.surface);
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _finish();
      },
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          scrolledUnderElevation: 0,
          titleSpacing: 0,
          title: _saveStatus(scheme),
          actions: [
            IconButton(
              key: const ValueKey('note-pin'),
              tooltip: _pinned
                  ? tr('Unpin', 'পিন সরান')
                  : tr('Pin', 'পিন করুন'),
              isSelected: _pinned,
              icon: Icon(
                _pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              ),
              onPressed: _togglePin,
            ),
            IconButton(
              key: const ValueKey('note-color'),
              tooltip: tr('Colour', 'রং'),
              icon: const Icon(Icons.palette_outlined),
              onPressed: _pickColor,
            ),
            PopupMenuButton<String>(
              key: const ValueKey('note-menu'),
              tooltip: tr('More', 'আরও'),
              onSelected: (v) {
                switch (v) {
                  case 'checklist':
                    _toggleChecklist();
                  case 'task':
                    _makeTask();
                  case 'copy':
                    _copy();
                  case 'share':
                    _share();
                  case 'info':
                    _info();
                  default:
                    _delete();
                }
              },
              itemBuilder: (_) => [
                _menuItem(
                  'checklist',
                  _checklist ? Icons.notes_rounded : Icons.checklist_rounded,
                  tr('Checklist', 'চেকলিস্ট'),
                  checked: _checklist,
                ),
                _menuItem(
                  'task',
                  Icons.add_task_rounded,
                  tr('Make a task', 'কাজ বানান'),
                ),
                _menuItem('copy', Icons.copy_rounded, tr('Copy', 'কপি করুন')),
                _menuItem('share', Icons.share_rounded, tr('Share', 'শেয়ার')),
                _menuItem(
                  'info',
                  Icons.info_outline_rounded,
                  tr('Note info', 'নোটের তথ্য'),
                ),
                _menuItem(
                  'delete',
                  Icons.delete_outline_rounded,
                  tr('Delete note', 'নোট মুছুন'),
                  danger: true,
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                children: [
                  TextField(
                    key: const ValueKey('note-title'),
                    controller: _title,
                    maxLength: kNoteTitleMax,
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) {
                      if (_checklist) {
                        if (_rows.isEmpty) {
                          _addRow();
                        } else {
                          _rows.first.focus.requestFocus();
                        }
                      } else {
                        _bodyFocus.requestFocus();
                      }
                    },
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                      color: scheme.onSurface,
                    ),
                    decoration: _plain.copyWith(
                      hintText: tr('Title', 'শিরোনাম'),
                    ),
                  ),
                  _metaLine(scheme),
                  const SizedBox(height: 14),
                  if (_checklist)
                    ..._checklistRows(scheme)
                  else
                    _bodyField(scheme),
                ],
              ),
            ),
            if (_listening) _listeningStrip(scheme),
            _bottomBar(scheme),
          ],
        ),
      ),
    );
  }

  /// "Saving…" · "Saved" · "Saved on this phone · syncs when online" (nothing for a new empty note).
  Widget _saveStatus(ColorScheme scheme) => ListenableBuilder(
    listenable: appState,
    builder: (context, _) {
      final muted = scheme.onSurfaceVariant;
      final (IconData, String, Color)? s;
      if (_id == null) {
        s = (_debounce != null && !_emptyForSave(_draft()))
            ? (Icons.sync_rounded, tr('Saving…', 'সেভ হচ্ছে…'), muted)
            : null;
      } else if (_debounce != null) {
        s = (Icons.sync_rounded, tr('Saving…', 'সেভ হচ্ছে…'), muted);
      } else if (appState.notePending(_id!)) {
        s = appState.offline
            ? (
                Icons.cloud_off_rounded,
                tr(
                  'Saved on this phone · syncs when online',
                  'ফোনে সেভ হয়েছে · নেট এলে সিঙ্ক হবে',
                ),
                AppColors.warn(scheme.brightness),
              )
            : (Icons.sync_rounded, tr('Saving…', 'সেভ হচ্ছে…'), muted);
      } else {
        s = (
          Icons.cloud_done_rounded,
          tr('Saved', 'সেভ হয়েছে'),
          AppColors.done(scheme.brightness),
        );
      }
      if (s == null) return const SizedBox.shrink();
      final (icon, label, color) = s;
      return Semantics(
        liveRegion: true,
        child: Row(
          key: const ValueKey('note-status'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  /// Under the title: "Edited 5 min ago" (or "New note").
  Widget _metaLine(ColorScheme scheme) => ListenableBuilder(
    listenable: appState,
    builder: (context, _) {
      final saved = _id == null ? null : appState.noteById(_id!);
      final label = saved == null
          ? tr('New note', 'নতুন নোট')
          : tr(
              'Edited ${noteRelativeTime(saved.updatedAt, notesClock())}',
              'সম্পাদিত ${noteRelativeTime(saved.updatedAt, notesClock())}',
            );
      final muted = scheme.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          children: [
            Icon(Icons.schedule_rounded, size: 14, color: muted),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                key: const ValueKey('note-edited'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: muted),
              ),
            ),
          ],
        ),
      );
    },
  );

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    bool checked = false,
    bool danger = false,
  }) {
    final color = danger ? Theme.of(context).colorScheme.error : null;
    return PopupMenuItem<String>(
      key: ValueKey('note-menu-$value'),
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label, style: TextStyle(color: color)),
          ),
          if (checked) const Icon(Icons.check_rounded, size: 18),
        ],
      ),
    );
  }

  Widget _bodyField(ColorScheme scheme) => TextField(
    key: const ValueKey('note-body'),
    controller: _body,
    focusNode: _bodyFocus,
    maxLength: kNoteBodyMax,
    maxLines: null,
    minLines: 10,
    keyboardType: TextInputType.multiline,
    textCapitalization: TextCapitalization.sentences,
    style: TextStyle(fontSize: 16, height: 1.6, color: scheme.onSurface),
    decoration: _plain.copyWith(hintText: tr('Write…', 'লিখুন…')),
  );

  List<Widget> _checklistRows(ColorScheme scheme) => [
    for (var i = 0; i < _rows.length; i++) _checkRow(i, _rows[i], scheme),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const ValueKey('note-add-item'),
        onPressed: _rows.length >= kNoteItemsMax ? null : () => _addRow(),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('Add item', 'আইটেম যোগ করুন')),
      ),
    ),
  ];

  Widget _checkRow(int i, _Row row, ColorScheme scheme) => Row(
    key: ObjectKey(row),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Checkbox(
        key: ValueKey('note-item-check-$i'),
        value: row.done,
        onChanged: (v) {
          setState(() => row.done = v ?? false);
          _changed();
        },
      ),
      Expanded(
        child: Focus(
          // a hardware/keyboard backspace in an empty item removes it
          onKeyEvent: (node, e) {
            if (e is KeyDownEvent &&
                e.logicalKey == LogicalKeyboardKey.backspace &&
                row.text.text.isEmpty) {
              _removeRow(row);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: TextField(
            key: ValueKey('note-item-$i'),
            controller: row.text,
            focusNode: row.focus,
            maxLength: kNoteItemMax,
            maxLines: null,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => _changed(),
            // Enter: the next item
            onEditingComplete: () => _addRow(after: _rows.indexOf(row)),
            style: TextStyle(
              fontSize: 16,
              height: 1.45,
              decoration: row.done ? TextDecoration.lineThrough : null,
              color: row.done ? scheme.onSurfaceVariant : scheme.onSurface,
            ),
            decoration: _plain.copyWith(
              hintText: tr('Item', 'আইটেম'),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
      ),
      IconButton(
        key: ValueKey('note-item-remove-$i'),
        tooltip: tr('Remove item', 'আইটেম সরান'),
        icon: Icon(
          Icons.close_rounded,
          size: 18,
          color: scheme.onSurfaceVariant,
        ),
        onPressed: () => _removeRow(row),
      ),
    ],
  );

  Widget _listeningStrip(ColorScheme scheme) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
    color: scheme.primaryContainer.withValues(alpha: 0.6),
    child: Row(
      children: [
        Icon(Icons.graphic_eq_rounded, size: 18, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            _partial.isEmpty
                ? tr('Listening… go ahead', 'শুনছি… বলুন')
                : _partial,
            key: const ValueKey('note-listening'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, color: scheme.onPrimaryContainer),
          ),
        ),
      ],
    ),
  );

  /// Stays above the keyboard: checklist toggle and mic on the left, words / checklist progress on the right.
  Widget _bottomBar(ColorScheme scheme) {
    final d = _draft();
    final String count;
    if (_checklist) {
      final p = checklistProgress([
        for (final r in _rows) NoteItem(r.text.text, done: r.done),
      ]);
      count = tr(
        '${p.done}/${p.total} done',
        '${n(p.done)}/${n(p.total)} সম্পন্ন',
      );
    } else {
      final w = noteWordCount(d);
      count = tr('$w ${w == 1 ? 'word' : 'words'}', '${n(w)} শব্দ');
    }
    return Material(
      color: scheme.surfaceContainerHigh.withValues(alpha: 0.6),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 18, 0),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('note-checklist-toggle'),
                  tooltip: _checklist
                      ? tr('Turn off checklist', 'চেকলিস্ট বন্ধ করুন')
                      : tr('Checklist', 'চেকলিস্ট'),
                  isSelected: _checklist,
                  icon: const Icon(Icons.checklist_rounded),
                  onPressed: _toggleChecklist,
                ),
                IconButton(
                  key: const ValueKey('note-mic'),
                  tooltip: _listening
                      ? tr('Stop', 'থামুন')
                      : tr('Dictate', 'বলে লিখুন'),
                  isSelected: _listening,
                  color: _listening ? scheme.primary : null,
                  icon: Icon(
                    _listening ? Icons.stop_rounded : Icons.mic_none_rounded,
                  ),
                  onPressed: _toggleMic,
                ),
                const Spacer(),
                Text(
                  count,
                  key: const ValueKey('note-count'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

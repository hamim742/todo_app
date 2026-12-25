import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart'
    show HapticFeedback, KeyDownEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../models/note.dart';
import '../services/app_links.dart' show shareText;
import '../services/speech_service.dart';
import '../utils/dates.dart';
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
  const NoteEditorScreen({super.key, this.noteId, this.speech});

  /// The note to edit; null starts a new one.
  final String? noteId;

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
    _lastSeen = _signature();
    _title.addListener(_changed);
    _body.addListener(_changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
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
    _debounce?.cancel();
    _debounce = null;
    final d = _draft();
    final empty = d.isEmpty;
    if (_id == null) {
      if (empty) return; // a new note is created only once it has content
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
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => _ColorSheet(selected: _color),
    );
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
    final text = noteShareText(_draft());
    if (text.trim().isEmpty) return;
    final ok = await shareText(text);
    if (!ok) {
      showToast(tr("Couldn't open sharing", 'শেয়ার করা গেল না'), error: true);
    }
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
    filled: false,
    isDense: true,
    counterText: '',
    contentPadding: EdgeInsets.symmetric(vertical: 8),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bg = noteSurface(_color, scheme);
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _finish();
      },
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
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
                  case 'share':
                    _share();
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
                _menuItem('share', Icons.share_rounded, tr('Share', 'শেয়ার')),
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
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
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
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                    decoration: _plain.copyWith(
                      hintText: tr('Title', 'শিরোনাম'),
                    ),
                  ),
                  if (_checklist) ..._checklistRows(scheme) else _bodyField(),
                ],
              ),
            ),
            _bottomBar(scheme, text),
          ],
        ),
      ),
    );
  }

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

  Widget _bodyField() => TextField(
    key: const ValueKey('note-body'),
    controller: _body,
    focusNode: _bodyFocus,
    maxLength: kNoteBodyMax,
    maxLines: null,
    minLines: 8,
    keyboardType: TextInputType.multiline,
    textCapitalization: TextCapitalization.sentences,
    decoration: _plain.copyWith(hintText: tr('Write…', 'লিখুন…')),
  );

  List<Widget> _checklistRows(ColorScheme scheme) => [
    const SizedBox(height: 4),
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
              decoration: row.done ? TextDecoration.lineThrough : null,
              color: row.done ? scheme.onSurfaceVariant : null,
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
        visualDensity: VisualDensity.compact,
        icon: Icon(
          Icons.close_rounded,
          size: 18,
          color: scheme.onSurfaceVariant,
        ),
        onPressed: () => _removeRow(row),
      ),
    ],
  );

  Widget _bottomBar(ColorScheme scheme, TextTheme text) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 16, 4),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('note-mic'),
            tooltip: _listening
                ? tr('Stop', 'থামুন')
                : tr('Dictate', 'বলে লিখুন'),
            isSelected: _listening,
            color: _listening ? scheme.primary : null,
            icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded),
            onPressed: _toggleMic,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _listening
                ? Text(
                    _partial.isEmpty
                        ? tr('Listening… go ahead', 'শুনছি… বলুন')
                        : _partial,
                    key: const ValueKey('note-listening'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: scheme.primary),
                  )
                : ListenableBuilder(
                    listenable: appState,
                    builder: (context, _) {
                      final n = _id == null ? null : appState.noteById(_id!);
                      if (n == null) return const SizedBox.shrink();
                      final when = dueLabel(n.updatedAt, DateTime.now());
                      return Text(
                        tr('Edited $when', 'সম্পাদিত: $when'),
                        key: const ValueKey('note-edited'),
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}

/// "রং": no colour plus the six soft tints.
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

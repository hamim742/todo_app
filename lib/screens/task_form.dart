import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/dates.dart';
import '../utils/smart_fill.dart';
import '../utils/voice_parser.dart';
import 'voice_sheet.dart';

const _repeatOptions = <String, String>{
  'none': 'Does not repeat',
  'daily': 'Every day',
  'weekly': 'Every week',
  'monthly': 'Every month',
};

const remindOptions = <int, String>{
  0: 'At time of task',
  5: '5 minutes before',
  10: '10 minutes before',
  30: '30 minutes before',
  60: '1 hour before',
  1440: '1 day before',
};

const _timePresets = <(String, int, int)>[
  ('Morning', 9, 0),
  ('Noon', 12, 0),
  ('Afternoon', 15, 0),
  ('Evening', 18, 0),
  ('Night', 21, 0),
];

/// [prefill] (from a spoken sentence) fills the new-task form so the user can review and save it.
Future<void> showTaskForm(BuildContext context, {Task? task, ParsedVoice? prefill, String? initialGoalId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 380),
      reverseDuration: Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    ),
    builder: (_) => _TaskForm(task: task, prefill: prefill, initialGoalId: initialGoalId),
  );
}

class _TaskForm extends StatefulWidget {
  const _TaskForm({this.task, this.prefill, this.initialGoalId});
  final Task? task;
  final String? initialGoalId;
  final ParsedVoice? prefill;

  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  Task? get _task => widget.task;
  late final _title = TextEditingController(text: _task?.title);
  late final _notes = TextEditingController(text: _task?.description);
  late DateTime _due = _task?.dueAt ?? _defaultDue();
  late int _remind = _task == null
      ? (remindOptions.containsKey(appState.defaultRemind) ? appState.defaultRemind : 0)
      : (remindOptions.containsKey(_task!.remindBefore) ? _task!.remindBefore : 0);
  late String _priority = _task?.priority ?? 'medium';
  late String _repeat = _task?.repeat ?? 'none';
  late String? _goalId = _task != null
      ? (appState.goals.any((g) => g.id == _task!.goalId) ? _task!.goalId : null)
      : (appState.goals.any((g) => g.id == widget.initialGoalId) ? widget.initialGoalId : null);
  bool _busy = false;
  String? _titleError, _timeError, _error;
  bool _customDay = false, _customTime = false;

  /// Fields just filled from speech — highlighted briefly so the user sees what changed.
  final Set<String> _flash = {};
  Timer? _flashTimer;

  final FocusNode _titleFocus = FocusNode();

  /// "Fill from text" — a date/time found in what the user typed (or dictated with the keyboard's microphone).
  Timer? _smartTimer;
  SmartFillSuggestion? _suggest;
  String _smartDismissed = '';

  @override
  void initState() {
    super.initState();
    final p = widget.prefill;
    if (p != null && _task == null) _fill(p);
  }

  static int _nearestRemind(int minutes) =>
      remindOptions.keys.reduce((a, b) => (a - minutes).abs() <= (b - minutes).abs() ? a : b);

  /// Fills only the fields the spoken sentence contained; everything else keeps its current value.
  void _fill(ParsedVoice p) {
    if (p.title.isNotEmpty) {
      _title.text = p.title;
      _titleError = null;
      _flash.add('title');
    }
    if (p.dueAt != null) {
      _due = p.dueAt!;
      _customDay = false;
      _customTime = false;
      _timeError = null;
      _flash.add('when');
    }
    if (p.repeat != null && _repeatOptions.containsKey(p.repeat)) {
      _repeat = p.repeat!;
      _flash.add('repeat');
    }
    if (p.priority == 'high') {
      _priority = 'high';
      _flash.add('priority');
    }
    if (p.remindBefore != null) {
      _remind = _nearestRemind(p.remindBefore!);
      _flash.add('remind');
    }
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(_flash.clear);
    });
  }

  Future<void> _speak() async {
    final r = await showVoiceSheet(
      context,
      // the mic can't be used: let the user type, or dictate with the keyboard's own microphone
      onTypeInstead: () {
        if (mounted) _titleFocus.requestFocus();
      },
    );
    if (!mounted || r == null) return;
    setState(() => _fill(r));
  }

  void _onTitleChanged(String text) {
    if (_titleError != null) setState(() => _titleError = null);
    if (_task != null) return; // editing an existing task: never second-guess its title
    _smartTimer?.cancel();
    if (text.trim().isEmpty) {
      if (_suggest != null) setState(() => _suggest = null);
      return;
    }
    _smartTimer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final s = smartFillFor(text);
      setState(() => _suggest = (s != null && s.source != _smartDismissed) ? s : null);
    });
  }

  void _applySuggestion() {
    final s = _suggest;
    if (s == null) return;
    setState(() {
      _fill(s.parsed);
      if (s.titleEmpty) _title.text = '';
      _suggest = null;
    });
  }

  void _dismissSuggestion() => setState(() {
        _smartDismissed = _suggest?.source ?? '';
        _suggest = null;
      });

  static DateTime _defaultDue() {
    final n = DateTime.now().add(const Duration(hours: 1));
    return DateTime(n.year, n.month, n.day, n.hour);
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    _smartTimer?.cancel();
    _titleFocus.dispose();
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _setDay(DateTime day, {bool custom = false}) => setState(() {
        _due = DateTime(day.year, day.month, day.day, _due.hour, _due.minute);
        _customDay = custom;
        _timeError = null;
      });

  void _setTime(int h, int m, {bool custom = false}) => setState(() {
        _due = DateTime(_due.year, _due.month, _due.day, h, m);
        _customTime = custom;
        _timeError = null;
      });

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (date != null) _setDay(date, custom: true);
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_due));
    if (time != null) _setTime(time.hour, time.minute, custom: true);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    setState(() {
      _titleError = title.isEmpty ? 'Give your task a name' : null;
      _timeError = (_task == null && !_due.isAfter(DateTime.now())) ? 'That time has already passed — pick a later time' : null;
      _error = null;
    });
    if (_titleError != null || _timeError != null) return;

    setState(() => _busy = true);
    final notes = _notes.text.trim();
    final err = _task == null
        ? await appState.addTask(
            title: title,
            description: notes,
            dueAt: _due,
            remindBefore: _remind,
            priority: _priority,
            repeat: _repeat,
            goalId: _goalId,
          )
        : await appState.updateTask(
            _task!,
            title: title,
            description: notes,
            dueAt: _due,
            remindBefore: _remind,
            priority: _priority,
            repeat: _repeat,
            goalId: _goalId,
          );
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
      );

  Widget _chip(String label, bool selected, VoidCallback onTap, {IconData? icon}) => ChoiceChip(
        label: Text(label),
        avatar: icon == null ? null : Icon(icon, size: 16),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final diff = dayDiff(_due, now);
    final goals = appState.goals;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_task == null ? 'New task' : 'Edit task',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
                    ),
            ),
            _Flash(
              active: _flash.contains('title'),
              child: TextField(
                controller: _title,
                focusNode: _titleFocus,
                autofocus: _task == null && (widget.prefill == null || widget.prefill!.title.isEmpty),
                textCapitalization: TextCapitalization.sentences,
                onChanged: _onTitleChanged,
                decoration: fieldDecoration(context, 'What do you need to do?', error: _titleError, icon: Icons.edit_outlined).copyWith(
                  suffixIcon: IconButton(
                    key: const ValueKey('voice-mic'),
                    tooltip: 'Speak your task',
                    icon: Icon(Icons.mic_rounded, color: scheme.primary),
                    onPressed: _speak,
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _suggest == null
                  ? const SizedBox(width: double.infinity)
                  : _SmartFillChip(suggestion: _suggest!, onApply: _applySuggestion, onDismiss: _dismissSuggestion),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              textCapitalization: TextCapitalization.sentences,
              decoration: fieldDecoration(context, 'Notes (optional)', icon: Icons.notes_rounded),
            ),
            _label('Day'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _chip('Today', diff == 0 && !_customDay, () => _setDay(now)),
                _chip('Tomorrow', diff == 1 && !_customDay, () => _setDay(now.add(const Duration(days: 1)))),
                _chip('Next week', diff == 7 && !_customDay, () => _setDay(now.add(const Duration(days: 7)))),
                _chip(
                  _customDay || (diff != 0 && diff != 1 && diff != 7) ? DateFormat('EEE, MMM d').format(_due) : 'Pick…',
                  _customDay || (diff != 0 && diff != 1 && diff != 7),
                  _pickDate,
                  icon: Icons.event_rounded,
                ),
              ],
            ),
            _label('Time'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _timePresets)
                  _chip('${p.$1} ${timeLabel(DateTime(2000, 1, 1, p.$2, p.$3))}',
                      !_customTime && _due.hour == p.$2 && _due.minute == p.$3, () => _setTime(p.$2, p.$3)),
                _chip(
                  _customTime || !_timePresets.any((p) => p.$2 == _due.hour && p.$3 == _due.minute)
                      ? timeLabel(_due)
                      : 'Custom…',
                  _customTime || !_timePresets.any((p) => p.$2 == _due.hour && p.$3 == _due.minute),
                  _pickTime,
                  icon: Icons.schedule_rounded,
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              child: _timeError == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_timeError!, style: TextStyle(color: scheme.error, fontSize: 12.5)),
                    ),
            ),
            const SizedBox(height: 10),
            _Flash(
              active: _flash.contains('when'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(color: scheme.primaryContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(16)),
                child: Row(
                  children: [
                    Icon(Icons.alarm_rounded, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(DateFormat('EEEE, MMM d · h:mm a').format(_due),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            _Flash(
              active: _flash.contains('remind'),
              child: DropdownButtonFormField<int>(
                key: ValueKey('remind-$_remind'),
                isExpanded: true,
                initialValue: _remind,
                decoration: fieldDecoration(context, 'Remind me', icon: Icons.notifications_active_outlined),
                items: [for (final e in remindOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _remind = v ?? 0),
              ),
            ),
            const SizedBox(height: 12),
            _Flash(
              active: _flash.contains('repeat'),
              child: DropdownButtonFormField<String>(
                key: ValueKey('repeat-$_repeat'),
                isExpanded: true,
                initialValue: _repeat,
                decoration: fieldDecoration(context, 'Repeat', icon: Icons.repeat_rounded),
                items: [for (final e in _repeatOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _repeat = v ?? 'none'),
              ),
            ),
            _label('Priority'),
            _Flash(
              active: _flash.contains('priority'),
              child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                for (final p in const ['low', 'medium', 'high'])
                  ButtonSegment(
                    value: p,
                    label: Text('${p[0].toUpperCase()}${p.substring(1)}'),
                    icon: Icon(Icons.circle, size: 11, color: priorityColor(p)),
                  ),
              ],
              selected: {_priority},
              onSelectionChanged: (s) => setState(() => _priority = s.first),
              ),
            ),
            if (goals.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: _goalId,
                decoration: fieldDecoration(context, 'Goal (optional)', icon: Icons.flag_outlined),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('No goal')),
                  for (final g in goals) DropdownMenuItem<String?>(value: g.id, child: Text(g.title)),
                ],
                onChanged: (v) => setState(() => _goalId = v),
              ),
            ],
            const SizedBox(height: 22),
            FilledButton(
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _busy
                    ? const SizedBox(key: ValueKey('b'), height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : Text(_task == null ? 'Save task' : 'Save changes', key: const ValueKey('t'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// Briefly tints a field that was just filled from speech.
class _Flash extends StatelessWidget {
  const _Flash({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: active ? scheme.primary.withValues(alpha: 0.16) : Colors.transparent,
        boxShadow: [if (active) BoxShadow(color: scheme.primary.withValues(alpha: 0.28), blurRadius: 12)],
      ),
      child: child,
    );
  }
}

/// "Fill from text: Tomorrow · 5:00 PM  [Apply] [✕]" — shown under the title when it contains a date/time etc.
class _SmartFillChip extends StatelessWidget {
  const _SmartFillChip({required this.suggestion, required this.onApply, required this.onDismiss});
  final SmartFillSuggestion suggestion;
  final VoidCallback onApply, onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.96, end: 1),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutBack,
        builder: (context, t, child) => Transform.scale(scale: t, alignment: Alignment.centerLeft, child: child),
        child: Container(
          key: const ValueKey('smart-fill'),
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(Icons.auto_fix_high_rounded, size: 18, color: scheme.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: 'Fill from text: ', style: TextStyle(fontWeight: FontWeight.w800)),
                    TextSpan(text: suggestion.summary),
                  ]),
                  style: TextStyle(color: scheme.onSecondaryContainer, fontSize: 13.5),
                ),
              ),
              TextButton(
                key: const ValueKey('smart-fill-apply'),
                onPressed: onApply,
                child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              IconButton(
                key: const ValueKey('smart-fill-dismiss'),
                tooltip: 'Dismiss',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSecondaryContainer),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

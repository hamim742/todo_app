import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/dates.dart';
import '../utils/prayer_anchor.dart';
import '../utils/prayer_times.dart';
import '../utils/repeat.dart';
import '../utils/smart_fill.dart';
import '../utils/time_clash.dart';
import '../utils/voice_parser.dart';
import '../widgets/draft_guard.dart';
import '../widgets/easy_time_picker.dart';
import 'voice_sheet.dart';
import '../l10n/lang.dart';

Map<String, String> get _repeatOptions => <String, String>{
  'none': tr('Does not repeat', 'রিপিট হবে না'),
  'daily': tr('Every day', 'প্রতিদিন'),
  'weekly': tr('Every week', 'প্রতি সপ্তাহে'),
  'monthly': tr('Every month', 'প্রতি মাসে'),
  'yearly': tr('Every year', 'প্রতি বছর'),
  'weekdays': tr('On chosen days', 'নির্দিষ্ট বারে'),
};

/// Day chips in the order a Bangladeshi calendar shows them (Saturday first). Values: 0 = Sunday … 6 = Saturday.
const _dayOrder = [6, 0, 1, 2, 3, 4, 5];
String _dayShort(int d) => tr(
  const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d],
  const ['রবি', 'সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি'][d],
);

/// Reminder lead times, labelled in the current UI language.
Map<int, String> get remindOptions => <int, String>{
  0: tr('At time of task', 'কাজের সময়েই'),
  5: tr('5 minutes before', '৫ মিনিট আগে'),
  10: tr('10 minutes before', '১০ মিনিট আগে'),
  15: tr('15 minutes before', '১৫ মিনিট আগে'),
  20: tr('20 minutes before', '২০ মিনিট আগে'),
  30: tr('30 minutes before', '৩০ মিনিট আগে'),
  60: tr('1 hour before', '১ ঘণ্টা আগে'),
  1440: tr('1 day before', '১ দিন আগে'),
};

/// "Remind again after" — a follow-up ring after the task's time while it is still pending (0 = off).
Map<int, String> get remindAfterOptions => <int, String>{
  0: tr('Off', 'বন্ধ'),
  5: tr('5 minutes after', '৫ মিনিট পরে'),
  10: tr('10 minutes after', '১০ মিনিট পরে'),
  15: tr('15 minutes after', '১৫ মিনিট পরে'),
  30: tr('30 minutes after', '৩০ মিনিট পরে'),
  60: tr('1 hour after', '১ ঘণ্টা পরে'),
};

/// One line under the reminder pickers: what will ring, and when.
/// "সন্ধ্যা ৬:৫০-এ আগাম নোটিফিকেশন · সন্ধ্যা ৭:০০-এ অ্যালার্ম · সন্ধ্যা ৭:১০-এ আবার মনে করাবে"
String remindPreview(DateTime due, int before, int after) {
  final parts = <String>[];
  if (before > 0) {
    final at = due.subtract(Duration(minutes: before));
    final prevDay = dayDiff(due, at) >= 1;
    final t = timeLabel(at);
    parts.add(
      prevDay
          ? tr('Heads-up the day before at $t', 'আগের দিন $t-এ আগাম নোটিফিকেশন')
          : tr('Heads-up at $t', '$t-এ আগাম নোটিফিকেশন'),
    );
  }
  parts.add(tr('alarm at ${timeLabel(due)}', '${timeLabel(due)}-এ অ্যালার্ম'));
  if (after > 0) {
    final t = timeLabel(due.add(Duration(minutes: after)));
    parts.add(tr('again at $t if not done', '$t-এ আবার মনে করাবে'));
  }
  final s = parts.join(' · ');
  return s[0].toUpperCase() + s.substring(1);
}

List<(String, int, int)> get _timePresets => <(String, int, int)>[
  (tr('Morning', 'সকাল'), 9, 0),
  (tr('Noon', 'দুপুর'), 12, 0),
  (tr('Afternoon', 'বিকাল'), 15, 0),
  (tr('Evening', 'সন্ধ্যা'), 18, 0),
  (tr('Night', 'রাত'), 21, 0),
];

String priorityLabel(String p) => switch (p) {
  'low' => tr('Low', 'কম'),
  'high' => tr('High', 'বেশি'),
  _ => tr('Medium', 'মাঝারি'),
};

/// The form's clock; tests replace it to pin "now".
@visibleForTesting
DateTime Function() taskFormNow = DateTime.now;

/// [prefill] (from a spoken sentence) fills the new-task form so the user can review and save it.
/// [initialTitle] starts a new task with that name (e.g. "Make a task" from a note).
Future<void> showTaskForm(
  BuildContext context, {
  Task? task,
  ParsedVoice? prefill,
  String? initialGoalId,
  String? initialTitle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // the form draws its own handle (DraftGuard) so a swipe down can ask before dropping typed text
    showDragHandle: false,
    useSafeArea: true,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 380),
      reverseDuration: Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    ),
    builder: (_) => _TaskForm(
      task: task,
      prefill: prefill,
      initialGoalId: initialGoalId,
      initialTitle: initialTitle,
    ),
  );
}

class _TaskForm extends StatefulWidget {
  const _TaskForm({
    this.task,
    this.prefill,
    this.initialGoalId,
    this.initialTitle,
  });
  final Task? task;
  final String? initialGoalId;
  final String? initialTitle;
  final ParsedVoice? prefill;

  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  Task? get _task => widget.task;
  late final _title = TextEditingController(
    text: _task?.title ?? widget.initialTitle,
  );
  late final _notes = TextEditingController(text: _task?.description);
  late DateTime _due = _task?.dueAt ?? _defaultDue();
  late int _remind = _task == null
      ? (remindOptions.containsKey(appState.defaultRemind)
            ? appState.defaultRemind
            : 0)
      : (remindOptions.containsKey(_task!.remindBefore)
            ? _task!.remindBefore
            : 0);
  late int _remindAfter = _task == null
      ? (remindAfterOptions.containsKey(appState.defaultRemindAfter)
            ? appState.defaultRemindAfter
            : 0)
      : _task!.remindAfter;
  late String _priority = _task?.priority ?? 'medium';

  /// Tied to a prayer ("আসরের পরে") instead of a clock time; [_due] is then that prayer's moment.
  late PrayerAnchor? _anchor = PrayerAnchor.parse(_task?.anchor);
  late String _repeat = _repeatOptions.containsKey(_task?.repeat)
      ? _task!.repeat
      : 'none';

  /// For 'weekdays': the chosen LOCAL weekdays (0 = Sunday … 6 = Saturday).
  late Set<int> _days = (_task != null && _task!.repeat == 'weekdays')
      ? utcToLocalDays(_task!.repeatDays, _task!.dueAt)
      : {_due.weekday % 7};
  late String? _goalId = _task != null
      ? (appState.goals.any((g) => g.id == _task!.goalId)
            ? _task!.goalId
            : null)
      : (appState.goals.any((g) => g.id == widget.initialGoalId)
            ? widget.initialGoalId
            : null);
  bool _busy = false;
  String? _titleError, _timeError, _error;
  bool _customDay = false, _customTime = false;

  /// A night hour (রাত ১২–৩) picked for today after it passed was moved to the coming night.
  bool _nightHint = false;

  /// A new repeating task whose chosen time already passed starts at its next occurrence
  /// instead of being refused. Null when nothing needs to move.
  DateTime? _rolledStart(DateTime now) {
    if (_task != null || _repeat == 'none' || _due.isAfter(now)) return null;
    return nextOccurrence(
      _due,
      _repeat,
      now,
      localToUtcDays(_days, _due),
      _due.day,
    );
  }

  /// The user picked a day / time / prayer by hand — Save must not overwrite it with what the title says.
  bool _whenTouched = false;

  /// Fields just filled from speech — highlighted briefly so the user sees what changed.
  final Set<String> _flash = {};
  Timer? _flashTimer;

  final FocusNode _titleFocus = FocusNode();

  /// "Fill from text" — a date/time found in what the user typed (or dictated with the keyboard's microphone).
  Timer? _smartTimer;
  SmartFillSuggestion? _suggest;
  String _smartDismissed = '';

  /// The title came from the microphone (counted as "created by voice"; only the fact, never the words).
  bool _viaVoice = false;

  @override
  void initState() {
    super.initState();
    final p = widget.prefill;
    if (p != null && _task == null) {
      _fill(p);
      _viaVoice = p.title.isNotEmpty;
    }
  }

  /// The closest offered lead time; a tie goes to the longer one (an earlier reminder beats a late one).
  static int _nearestRemind(int minutes) => remindOptions.keys.reduce(
    (a, b) => (a - minutes).abs() < (b - minutes).abs() ? a : b,
  );

  /// Fills only the fields the spoken sentence contained; everything else keeps its current value.
  void _fill(ParsedVoice p) {
    if (p.title.isNotEmpty) {
      _title.text = p.title;
      _titleError = null;
      _flash.add('title');
    }
    if (p.dueAt != null) {
      _due = p.dueAt!;
      _anchor = PrayerAnchor.parse(p.anchor);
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
    setState(() {
      _fill(r);
      _viaVoice = true;
    });
  }

  void _onTitleChanged(String text) {
    if (_titleError != null) setState(() => _titleError = null);
    if (_task != null) {
      return; // editing an existing task: never second-guess its title
    }
    _smartTimer?.cancel();
    if (text.trim().isEmpty) {
      if (_suggest != null) setState(() => _suggest = null);
      return;
    }
    _smartTimer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final s = smartFillFor(text);
      setState(
        () => _suggest = (s != null && s.source != _smartDismissed) ? s : null,
      );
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
    final n = taskFormNow().add(const Duration(hours: 1));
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
    _whenTouched = true;
    final a = _anchor;
    _due = a != null
        ? a.timeOn(
            day,
            appState.ramadanDistrict,
          ) // the prayer's time on the new day
        : DateTime(day.year, day.month, day.day, _due.hour, _due.minute);
    _customDay = custom;
    _timeError = null;
    _nightHint = false;
  });

  void _setTime(int h, int m, {bool custom = false}) => setState(() {
    _whenTouched = true;
    _due = DateTime(_due.year, _due.month, _due.day, h, m);
    _anchor = null; // a clock time unties it from the prayer
    _customTime = custom;
    _timeError = null;
    _nightHint = false;
  });

  Future<void> _pickDate() async {
    dropFocus();
    final date = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: taskFormNow().subtract(const Duration(days: 1)),
      lastDate: taskFormNow().add(const Duration(days: 365 * 5)),
    );
    if (date != null) _setDay(date, custom: true);
  }

  Future<void> _pickTime() async {
    dropFocus();
    final time = await showEasyTimePicker(
      context,
      initial: TimeOfDay.fromDateTime(_due),
    );
    if (time == null || !mounted) return;
    final now = taskFormNow();
    // "রাত ১টা" picked for today when 1 AM is already behind us means the coming night
    final tonight =
        time.hour <= 3 &&
        _anchor == null &&
        dayDiff(_due, now) == 0 &&
        !DateTime(
          now.year,
          now.month,
          now.day,
          time.hour,
          time.minute,
        ).isAfter(now);
    if (tonight) {
      final next = DateTime(now.year, now.month, now.day + 1);
      _setDay(next);
    }
    _setTime(time.hour, time.minute, custom: true);
    if (tonight) setState(() => _nightHint = true);
  }

  /// "+15 min" on the clash warning: moves the time on, keeping the day's other settings.
  void _shiftTime(int minutes) {
    HapticFeedback.selectionClick();
    final t = _due.add(Duration(minutes: minutes));
    setState(() {
      _whenTouched = true;
      _due = t;
      _anchor = null;
      _customTime = true;
      _customDay = _customDay || dayDiff(t, taskFormNow()) > 1;
      _timeError = null;
      _nightHint = false;
    });
  }

  /// Amber note under the time when another pending task sits within 15 minutes of it. Saving stays allowed.
  Widget _clashWarning(List<Task> clashes) {
    final warn = AppColors.warn(Theme.of(context).brightness);
    final first = clashes.first;
    final more = clashes.length - 1;
    final text =
        tr(
          'Another task at this time: «${first.title}» (${timeLabel(first.dueAt)})',
          'এই সময়ে আরেকটা কাজ আছে: «${first.title}» (${timeLabel(first.dueAt)})',
        ) +
        (more > 0 ? tr(' · $more more', ' · আরও ${n(more)}টা') : '');
    Widget action(String key, String label, VoidCallback onTap) => ActionChip(
      key: ValueKey(key),
      label: Text(label),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      labelStyle: TextStyle(
        color: warn,
        fontWeight: FontWeight.w700,
        fontSize: 12.5,
      ),
      side: BorderSide(color: warn.withValues(alpha: 0.5)),
      backgroundColor: warn.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    return Container(
      key: const ValueKey('clash-warning'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: warn.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: warn.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.event_busy_rounded, size: 18, color: warn),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  key: const ValueKey('clash-text'),
                  style: TextStyle(
                    color: warn,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              action('clash-plus-15', tr('+15 min', '+১৫ মিনিট'), () {
                _shiftTime(15);
              }),
              action('clash-plus-30', tr('+30 min', '+৩০ মিনিট'), () {
                _shiftTime(30);
              }),
              action('clash-pick', tr('Pick a time', 'সময় বাছুন'), _pickTime),
            ],
          ),
        ],
      ),
    );
  }

  /// One-off task with a past time: same clock time, tomorrow.
  void _sameTimeTomorrow() {
    HapticFeedback.selectionClick();
    final now = taskFormNow();
    var day = DateTime(_due.year, _due.month, _due.day + 1);
    if (dayDiff(day, now) < 1) day = DateTime(now.year, now.month, now.day + 1);
    _setDay(day);
  }

  /// "আসরের পরে" etc.: the five prayers for the chosen day, each with before / at / after.
  Future<void> _pickPrayer() async {
    dropFocus();
    final day = DateTime(_due.year, _due.month, _due.day);
    final district = appState.ramadanDistrict;

    final picked = await showModalBottomSheet<PrayerAnchor>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('Tie it to a prayer', 'নামাজের সময় ধরে'),
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                Text(
                  tr(
                    '${shortDate(day)} · ${district.en} · the time follows the prayer every day',
                    '${shortDate(day)} · ${district.bn} · সময়টা প্রতিদিন নামাজের সাথে মিলিয়ে চলবে',
                  ),
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                for (final p in Prayer.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                prayerName(p),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                prayerTimeLabel(
                                  p,
                                  prayerStartFor(day, p, district),
                                ),
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final w in AnchorWhen.values) ...[
                          const SizedBox(width: 6),
                          ChoiceChip(
                            key: ValueKey('anchor-${p.name}-${w.name}'),
                            label: Text(switch (w) {
                              AnchorWhen.before => tr('Before', 'আগে'),
                              AnchorWhen.at => tr('At', 'সময়ে'),
                              AnchorWhen.after => tr('After', 'পরে'),
                            }),
                            selected: _anchor == PrayerAnchor(p, w),
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                Navigator.pop(ctx, PrayerAnchor(p, w)),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  tr(
                    'Before = 30 min before the prayer starts · After = 30 min after (Maghrib: 20)',
                    'আগে = ওয়াক্ত শুরুর ৩০ মিনিট আগে · পরে = ৩০ মিনিট পরে (মাগরিবে ২০)',
                  ),
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    setState(() {
      _whenTouched = true;
      _anchor = picked;
      _due = picked.timeOn(day, district);
      _customTime = false;
      _timeError = null;
    });
  }

  Future<void> _save() async {
    // A sentence like "কাল সকাল ৯টায় ডাক্তার" typed and saved straight away: use what it says (without waiting
    // for the "Fill from text" tap most people never notice), unless the day/time was set by hand.
    if (_task == null && !_whenTouched) {
      final s = smartFillFor(_title.text);
      if (s != null && s.source != _smartDismissed) {
        _smartTimer?.cancel();
        setState(() {
          final keepTitle = _title.text;
          _fill(s.parsed);
          if (s.titleEmpty) _title.text = keepTitle; // only a date/time was typed: keep the words as the name
          _suggest = null;
        });
      }
    }
    final title = _title.text.trim();
    setState(() {
      _titleError = title.isEmpty
          ? tr('Give your task a name', 'কাজের একটা নাম দিন')
          : null;
      _timeError =
          (_task == null && _repeat == 'none' && !_due.isAfter(taskFormNow()))
          ? tr(
              'That time has already passed — pick a later time',
              'এই সময় পার হয়ে গেছে — পরের কোনো সময় দিন',
            )
          : null;
      _error = null;
    });
    if (_titleError != null || _timeError != null) {
      dropFocus(); // let the error be seen instead of the keyboard
      return;
    }

    // a repeating task whose time today already passed starts at its next occurrence
    final rolled = _rolledStart(taskFormNow());
    if (rolled != null) _due = rolled;

    setState(() => _busy = true);
    final notes = _notes.text.trim();
    final err = _task == null
        ? await appState.addTask(
            title: title,
            description: notes,
            dueAt: _due,
            remindBefore: _remind,
            remindAfter: _remindAfter,
            priority: _priority,
            repeat: _repeat,
            repeatDays: localToUtcDays(_days, _due),
            goalId: _goalId,
            anchor: _anchor?.encode(),
            viaVoice: _viaVoice,
          )
        : await appState.updateTask(
            _task!,
            title: title,
            description: notes,
            dueAt: _due,
            remindBefore: _remind,
            remindAfter: _remindAfter,
            priority: _priority,
            repeat: _repeat,
            repeatDays: localToUtcDays(_days, _due),
            goalId: _goalId,
            anchor: _anchor?.encode(),
          );
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context);
    } else {
      dropFocus();
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  /// One quiet line under the time: a repeating task rolled to its next occurrence, or a
  /// night hour that was read as the coming night.
  String? _timeNote(DateTime now) {
    final rolled = _rolledStart(now);
    if (rolled != null) {
      final when = isBn
          ? '${relativeDay(rolled, now)} ${timeLabel(rolled)}'
          : '${relativeDay(rolled, now)} at ${timeLabel(rolled)}';
      return dayDiff(_due, now) == 0
          ? tr(
              "Today's time has passed — starts $when",
              'আজকের সময় পেরিয়ে গেছে — $when থেকে শুরু',
            )
          : tr(
              'That time has passed — starts $when',
              'এই সময় পেরিয়ে গেছে — $when থেকে শুরু',
            );
    }
    if (_nightHint && _anchor == null) {
      final h = _due.hour % 12 == 0 ? 12 : _due.hour % 12;
      return tr(
        '$h AM means the coming night (tomorrow\'s date)',
        'রাত ${n(h)}টা মানে আজ রাতের পরের ${n(h)}টা (আগামীকাল তারিখ)',
      );
    }
    return null;
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontWeight: FontWeight.w800),
    ),
  );

  Widget _chip(
    String label,
    bool selected,
    VoidCallback onTap, {
    IconData? icon,
  }) => ChoiceChip(
    label: Text(label),
    avatar: icon == null ? null : Icon(icon, size: 16),
    selected: selected,
    showCheckmark: false,
    onSelected: (_) => onTap(),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );

  /// Which days a 'weekdays' task repeats on, plus a one-tap "Sun–Thu" (the Bangladeshi work / school week).
  Widget _dayPicker(BuildContext context) {
    const workWeek = {0, 1, 2, 3, 4};
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in _dayOrder)
                FilterChip(
                  key: ValueKey('repeat-day-$d'),
                  label: Text(_dayShort(d)),
                  selected: _days.contains(d),
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (on) => setState(() {
                    // never leave it empty: the last day stays selected
                    if (on) {
                      _days = {..._days, d};
                    } else if (_days.length > 1) {
                      _days = {..._days}..remove(d);
                    }
                  }),
                ),
            ],
          ),
          TextButton.icon(
            key: const ValueKey('repeat-workweek'),
            onPressed: () => setState(() => _days = {...workWeek}),
            icon: const Icon(Icons.work_outline_rounded, size: 18),
            label: Text(
              tr('Sun–Thu (work / school)', 'রবি–বৃহস্পতি (অফিস / স্কুল)'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = taskFormNow();
    final diff = dayDiff(_due, now);
    final goals = appState.goals;
    // a new repeating task whose time today passed: check where it will really start
    final clashes = clashingTasks(
      appState.tasks,
      _rolledStart(now) ?? _due,
      editing: _task,
    );

    return DraftGuard(
      fields: [_title, _notes],
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          // keyboard, or the system navigation bar under the sheet
          MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom +
              20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _task == null
                    ? tr('New task', 'নতুন কাজ')
                    : tr('Edit task', 'কাজ এডিট করুন'),
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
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
                        child: Text(
                          _error!,
                          style: TextStyle(color: scheme.onErrorContainer),
                        ),
                      ),
              ),
              _Flash(
                active: _flash.contains('title'),
                child: TextField(
                  controller: _title,
                  focusNode: _titleFocus,
                  autofocus:
                      _task == null &&
                      (widget.prefill == null || widget.prefill!.title.isEmpty),
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: _onTitleChanged,
                  decoration:
                      fieldDecoration(
                        context,
                        tr('What do you need to do?', 'কী করতে হবে?'),
                        error: _titleError,
                        icon: Icons.edit_outlined,
                      ).copyWith(
                        suffixIcon: IconButton(
                          key: const ValueKey('voice-mic'),
                          tooltip: tr('Speak your task', 'বলে কাজ যোগ করুন'),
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
                    : _SmartFillChip(
                        suggestion: _suggest!,
                        onApply: _applySuggestion,
                        onDismiss: _dismissSuggestion,
                      ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                textCapitalization: TextCapitalization.sentences,
                decoration: fieldDecoration(
                  context,
                  tr('Notes (optional)', 'নোট (চাইলে লিখুন)'),
                  icon: Icons.notes_rounded,
                ),
              ),
              _label(tr('Day', 'দিন')),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(
                    tr('Today', 'আজ'),
                    diff == 0 && !_customDay,
                    () => _setDay(now),
                  ),
                  _chip(
                    tr('Tomorrow', 'আগামীকাল'),
                    diff == 1 && !_customDay,
                    () => _setDay(now.add(const Duration(days: 1))),
                  ),
                  _chip(
                    tr('Next week', 'আগামী সপ্তাহ'),
                    diff == 7 && !_customDay,
                    () => _setDay(now.add(const Duration(days: 7))),
                  ),
                  _chip(
                    _customDay || (diff != 0 && diff != 1 && diff != 7)
                        ? shortDate(_due)
                        : tr('Pick…', 'তারিখ বাছুন…'),
                    _customDay || (diff != 0 && diff != 1 && diff != 7),
                    _pickDate,
                    icon: Icons.event_rounded,
                  ),
                ],
              ),
              _label(tr('Time', 'সময়')),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in _timePresets)
                    _chip(
                      isBn
                          ? timeLabel(DateTime(2000, 1, 1, p.$2, p.$3))
                          : '${p.$1} ${timeLabel(DateTime(2000, 1, 1, p.$2, p.$3))}',
                      _anchor == null &&
                          !_customTime &&
                          _due.hour == p.$2 &&
                          _due.minute == p.$3,
                      () => _setTime(p.$2, p.$3),
                    ),
                  _chip(
                    _anchor == null &&
                            (_customTime ||
                                !_timePresets.any(
                                  (p) =>
                                      p.$2 == _due.hour && p.$3 == _due.minute,
                                ))
                        ? timeLabel(_due)
                        : tr('Custom…', 'অন্য সময়…'),
                    _anchor == null &&
                        (_customTime ||
                            !_timePresets.any(
                              (p) => p.$2 == _due.hour && p.$3 == _due.minute,
                            )),
                    _pickTime,
                    icon: Icons.schedule_rounded,
                  ),
                  if (appState.prayerTimesEnabled || _anchor != null)
                    KeyedSubtree(
                      key: const ValueKey('prayer-chip'),
                      child: _chip(
                        _anchor?.label ?? tr('By prayer time…', 'নামাজ ধরে…'),
                        _anchor != null,
                        _pickPrayer,
                        icon: Icons.mosque_rounded,
                      ),
                    ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                child: _timeError == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _timeError!,
                              style: TextStyle(
                                color: scheme.error,
                                fontSize: 12.5,
                              ),
                            ),
                            if (_repeat == 'none')
                              TextButton.icon(
                                key: const ValueKey('same-time-tomorrow'),
                                onPressed: _sameTimeTomorrow,
                                icon: const Icon(Icons.redo_rounded, size: 18),
                                label: Text(
                                  tr(
                                    'Same time tomorrow',
                                    'আগামীকাল একই সময়ে',
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                child: clashes.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : _clashWarning(clashes),
              ),
              if (_timeNote(now) case final note?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          note,
                          key: const ValueKey('time-note'),
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              _Flash(
                active: _flash.contains('when'),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.alarm_rounded, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _anchor == null
                              ? dateTimeLabel(_due)
                              : '${dateTimeLabel(_due)} · ${_anchor!.label}',
                          key: const ValueKey('when-summary'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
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
                  decoration: fieldDecoration(
                    context,
                    tr('Remind before', 'আগে মনে করাও'),
                    icon: Icons.notifications_active_outlined,
                  ),
                  items: [
                    for (final e in remindOptions.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onTap: dropFocus,
                  onChanged: (v) {
                    dropFocus();
                    setState(() => _remind = v ?? 0);
                  },
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                key: ValueKey('remind-after-$_remindAfter'),
                isExpanded: true,
                initialValue: _remindAfter,
                decoration: fieldDecoration(
                  context,
                  tr('Remind again after', 'পরে আবার মনে করাও'),
                  icon: Icons.notifications_paused_outlined,
                ),
                items: [
                  for (final e in remindAfterOptions.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                  // an unusual value set elsewhere (e.g. 45 min) stays as it is
                  if (!remindAfterOptions.containsKey(_remindAfter))
                    DropdownMenuItem(
                      value: _remindAfter,
                      child: Text(
                        tr(
                          '$_remindAfter minutes after',
                          '${n(_remindAfter)} মিনিট পরে',
                        ),
                      ),
                    ),
                ],
                onTap: dropFocus,
                onChanged: (v) {
                  dropFocus();
                  setState(() => _remindAfter = v ?? 0);
                },
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        remindPreview(_due, _remind, _remindAfter),
                        key: const ValueKey('remind-preview'),
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _Flash(
                active: _flash.contains('repeat'),
                child: DropdownButtonFormField<String>(
                  key: ValueKey('repeat-$_repeat'),
                  isExpanded: true,
                  initialValue: _repeat,
                  decoration: fieldDecoration(
                    context,
                    tr('Repeat', 'রিপিট'),
                    icon: Icons.repeat_rounded,
                  ),
                  items: [
                    for (final e in _repeatOptions.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onTap: dropFocus,
                  onChanged: (v) {
                    dropFocus();
                    setState(() => _repeat = v ?? 'none');
                  },
                ),
              ),
              if (_repeat == 'weekdays') _dayPicker(context),
              _label(tr('Priority', 'গুরুত্ব')),
              _Flash(
                active: _flash.contains('priority'),
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    for (final p in const ['low', 'medium', 'high'])
                      ButtonSegment(
                        value: p,
                        label: Text(priorityLabel(p)),
                        icon: Icon(
                          Icons.circle,
                          size: 11,
                          color: priorityColor(p, Theme.of(context).brightness),
                        ),
                      ),
                  ],
                  selected: {_priority},
                  onSelectionChanged: (s) =>
                      setState(() => _priority = s.first),
                ),
              ),
              if (goals.isNotEmpty) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  initialValue: _goalId,
                  decoration: fieldDecoration(
                    context,
                    tr('Goal (optional)', 'লক্ষ্য (চাইলে বেছে নিন)'),
                    icon: Icons.flag_outlined,
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(tr('No goal', 'কোনো লক্ষ্য নেই')),
                    ),
                    for (final g in goals)
                      DropdownMenuItem<String?>(
                        value: g.id,
                        child: Text(g.title),
                      ),
                  ],
                  onTap: dropFocus,
                  onChanged: (v) {
                    dropFocus();
                    setState(() => _goalId = v);
                  },
                ),
              ],
              const SizedBox(height: 22),
              FilledButton(
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _busy
                      ? const SizedBox(
                          key: ValueKey('b'),
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        )
                      : Text(
                          _task == null
                              ? tr('Save task', 'কাজ সেভ করুন')
                              : tr('Save changes', 'সেভ করুন'),
                          key: const ValueKey('t'),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              // editing: delete is right here too (swiping a card left is easy to miss)
              if (_task != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const ValueKey('task-delete'),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.error,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _busy ? null : _delete,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(tr('Delete task', 'কাজটা মুছুন')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Same as swiping the card away: gone at once, with "Undo" for a few seconds.
  void _delete() {
    final task = _task!;
    Navigator.pop(context);
    appState.deleteWithUndo(task, onError: (m) => showToast(m, error: true));
    showUndo(
      tr('Deleted "${task.title}"', '"${task.title}" মুছে ফেলা হয়েছে'),
      () => appState.undoDelete(task),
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
        color: active
            ? scheme.primary.withValues(alpha: 0.16)
            : Colors.transparent,
        boxShadow: [
          if (active)
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.28),
              blurRadius: 12,
            ),
        ],
      ),
      child: child,
    );
  }
}

/// "Fill from text: Tomorrow · 5:00 PM  [Apply] [✕]" — shown under the title when it contains a date/time etc.
class _SmartFillChip extends StatelessWidget {
  const _SmartFillChip({
    required this.suggestion,
    required this.onApply,
    required this.onDismiss,
  });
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
        builder: (context, t, child) => Transform.scale(
          scale: t,
          alignment: Alignment.centerLeft,
          child: child,
        ),
        child: Container(
          key: const ValueKey('smart-fill'),
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(
                Icons.auto_fix_high_rounded,
                size: 18,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: tr('Fill from text: ', 'লেখা থেকে বুঝলাম: '),
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      TextSpan(text: suggestion.summary),
                    ],
                  ),
                  style: TextStyle(
                    color: scheme.onSecondaryContainer,
                    fontSize: 13.5,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('smart-fill-apply'),
                onPressed: onApply,
                child: Text(
                  tr('Apply', 'বসিয়ে দিন'),
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                key: const ValueKey('smart-fill-dismiss'),
                tooltip: tr('Dismiss', 'বাদ দিন'),
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: scheme.onSecondaryContainer,
                ),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

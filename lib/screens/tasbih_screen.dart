// Tasbih counter: pick a dhikr (each with its usual count), the after-salah tasbih (33 · 33 · 34, moving on by
// itself) or a free count, then tap anywhere in the big lower area. Counts, today's total, the lifetime total and
// the last 30 days are kept on the phone (IbadatStore).

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart' show showToast;
import '../models/ibadat.dart';
import '../services/ibadat_store.dart';
import '../theme.dart';
import '../widgets/app_dialog.dart';
import '../widgets/islamic_icons.dart';
import 'ibadat_reading.dart';

void openTasbih(BuildContext context, {String? mode}) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => TasbihScreen(mode: mode)));

/// "dhikr:astaghfirullah" → "dhikr-astaghfirullah" (for widget keys).
String tasbihModeKey(String mode) => mode.replaceAll(':', '-');

class TasbihScreen extends StatefulWidget {
  const TasbihScreen({super.key, this.store, this.mode});
  final IbadatStore? store;

  /// Start in this mode (see [TasbihModes]); the last one used otherwise.
  final String? mode;

  @override
  State<TasbihScreen> createState() => _TasbihScreenState();
}

class _TasbihScreenState extends State<TasbihScreen> {
  late final IbadatStore _store = widget.store ?? IbadatStore.instance;
  String? _message;
  Timer? _messageTimer;

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded().then((_) {
      final m = widget.mode;
      if (m != null && mounted) _store.setMode(m);
    });
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    super.dispose();
  }

  void _say(String m) {
    _messageTimer?.cancel();
    setState(() => _message = m);
    _messageTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _message = null);
    });
  }

  /// The dhikr on screen for [mode] at its current count (null for a free count).
  Dhikr? _current(IbadatContent c, String mode, TasbihPlan plan) {
    final d = TasbihModes.dhikrId(mode);
    if (d != null) return c.dhikrById(d);
    final s = c.sequence(TasbihModes.sequenceId(mode) ?? '');
    if (s == null || s.steps.isEmpty) return null;
    final step = plan.at(_store.count(mode)).step.clamp(0, s.steps.length - 1);
    return c.dhikrById(s.steps[step]);
  }

  TasbihPlan _plan(String mode, IbadatContent c) =>
      TasbihPlan.of(mode, c, targets: _store.targets);

  /// The dhikr the last tap counted (in a sequence: the phrase of that tap, not the next one).
  String? _lastSaid(IbadatContent c, String mode) {
    final d = TasbihModes.dhikrId(mode);
    if (d != null) return d;
    final s = c.sequence(TasbihModes.sequenceId(mode) ?? '');
    final count = _store.count(mode);
    if (s == null || s.steps.isEmpty || count <= 0) return null;
    final step = _plan(mode, c).at(count - 1).step.clamp(0, s.steps.length - 1);
    return s.steps[step];
  }

  void _undo() {
    final c = IbadatContent.loaded;
    final mode = _store.mode;
    final said = c == null ? null : _lastSaid(c, mode);
    if (_store.undo(mode, dhikrId: said) && _store.haptics) {
      HapticFeedback.lightImpact();
    }
  }

  /// "Target: 100" → 33 / 70 / 100 / 1000 / any number, kept for this dhikr.
  Future<void> _pickTarget(Dhikr d) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TargetSheet(dhikr: d, current: _store.targetFor(d)),
    );
    if (picked == null || !mounted) return;
    HapticFeedback.selectionClick();
    await _store.setTarget(d.id, picked, usual: d.target);
    showToast(
      tr(
        'Target for ${d.pronEn}: $picked',
        '${bnPossessive(d.pronBn)} লক্ষ্য: ${n(picked)} বার',
      ),
    );
  }

  void _tap(IbadatContent c) {
    final mode = _store.mode;
    final plan = _plan(mode, c);
    final before = _current(c, mode, plan);
    final e = _store.tap(mode, plan, dhikrId: before?.id);
    switch (e) {
      case TasbihEvent.counted:
        if (_store.haptics) HapticFeedback.selectionClick();
      case TasbihEvent.target:
        if (_store.haptics) HapticFeedback.heavyImpact();
        final t = plan.steps.first;
        final m = tr(
          '${before?.pronEn ?? ''} × $t — done ✓',
          '${before?.pronBn ?? ''} ${n(t)} বার পূর্ণ হয়েছে ✓',
        );
        _say(m);
        showToast(m);
      case TasbihEvent.step:
        if (_store.haptics) HapticFeedback.heavyImpact();
        final next = _current(c, mode, plan);
        final pos = plan.at(_store.count(mode) - 1);
        final m = tr(
          '${before?.pronEn ?? ''} × ${pos.stepTarget} ✓ — now ${next?.pronEn ?? ''}',
          '${before?.pronBn ?? ''} ${n(pos.stepTarget ?? 0)} বার ✓ — এবার ${next?.pronBn ?? ''}',
        );
        _say(m);
      case TasbihEvent.done:
        if (_store.haptics) HapticFeedback.heavyImpact();
        final seq = c.sequence(TasbihModes.sequenceId(mode) ?? '');
        final m = tr(
          '${seq?.titleEn ?? 'Tasbih'} complete ✓',
          '${seq?.titleBn ?? 'তাসবিহ'} পূর্ণ হয়েছে ✓',
        );
        _say(m);
        showToast(m);
    }
  }

  Future<void> _reset() async {
    final ok = await showConfirmDialog(
      context,
      title: tr('Start this count again?', 'গণনা শূন্য থেকে শুরু করবেন?'),
      message: tr(
        'Today’s total and the history are kept.',
        'আজকের মোট আর আগের হিসাব থেকে যাবে।',
      ),
      confirmLabel: tr('Reset', 'শূন্য করুন'),
      cancelLabel: tr('Cancel', 'বাতিল'),
      tone: AppDialogTone.warning,
      icon: Icons.restart_alt_rounded,
    );
    if (ok == true) {
      await _store.reset(_store.mode);
      _messageTimer?.cancel();
      if (mounted) setState(() => _message = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    return Scaffold(
      appBar: AppBar(
        title: IslamicTitle(
          IslamicGlyph.tasbih,
          tr('Tasbih', 'তাসবিহ'),
          color: AppColors.today(b),
        ),
        actions: [
          ListenableBuilder(
            listenable: _store,
            builder: (context, _) => IconButton(
              key: const ValueKey('tasbih-haptic'),
              tooltip: _store.haptics
                  ? tr('Vibration on', 'ভাইব্রেশন চালু')
                  : tr('Vibration off', 'ভাইব্রেশন বন্ধ'),
              icon: Icon(
                _store.haptics
                    ? Icons.vibration_rounded
                    : Icons.mobile_off_rounded,
                color: _store.haptics ? AppColors.today(b) : null,
              ),
              onPressed: () => _store.setHaptics(!_store.haptics),
            ),
          ),
          IconButton(
            key: const ValueKey('tasbih-undo'),
            tooltip: tr('Undo one (−1)', 'একটি কমান (−১)'),
            icon: const Icon(Icons.undo_rounded),
            onPressed: _undo,
          ),
          IconButton(
            key: const ValueKey('tasbih-reset'),
            tooltip: tr('Reset', 'শূন্য করুন'),
            icon: const Icon(Icons.restart_alt_rounded),
            onPressed: _reset,
          ),
        ],
      ),
      body: IbadatContentBuilder(
        builder: (context, c) => ListenableBuilder(
          listenable: _store,
          builder: (context, _) => _body(context, c),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, IbadatContent c) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final mode = _store.mode;
    final plan = _plan(mode, c);
    final count = _store.count(mode);
    final single = TasbihModes.dhikrId(mode) != null;
    final pos = plan.at(count);
    final dhikr = _current(c, mode, plan);
    final seq = c.sequence(TasbihModes.sequenceId(mode) ?? '');

    final modes = <(String, String)>[
      for (final s in c.sequences)
        (
          TasbihModes.sequence(s.id),
          tr('${s.titleEn} 33·33·34', '${s.titleBn} ৩৩·৩৩·৩৪'),
        ),
      for (final d in c.dhikr) (TasbihModes.dhikr(d.id), d.pron),
      (TasbihModes.free, tr('Free count', 'নিজের মতো')),
    ];

    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView(
            key: const ValueKey('tasbih-modes'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            children: [
              for (final (m, label) in modes)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: ValueKey('tasbih-mode-${tasbihModeKey(m)}'),
                    label: Text(label),
                    selected: m == mode,
                    onSelected: (_) {
                      _messageTimer?.cancel();
                      _message = null;
                      _store.setMode(m);
                    },
                  ),
                ),
            ],
          ),
        ),
        _TodayRow(store: _store),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Column(
              children: [
                if (seq != null)
                  Text(
                    tr(
                      'Step ${pos.step + 1} of ${seq.steps.length}',
                      'ধাপ ${n(pos.step + 1)} / ${n(seq.steps.length)}',
                    ),
                    key: const ValueKey('tasbih-step'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.tomorrow(b),
                    ),
                  ),
                if (dhikr != null) ...[
                  ArabicText(
                    dhikr.arabic,
                    key: const ValueKey('tasbih-arabic'),
                    size: 26,
                    maxLines: 1,
                    align: TextAlign.center,
                  ),
                  Text(
                    dhikr.pron,
                    key: const ValueKey('tasbih-pron'),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    dhikr.meaning,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _DhikrStats(
                    store: _store,
                    dhikr: dhikr,
                    // one dhikr: its target can be changed; the 33·33·34 sequence keeps its fixed counts
                    onTarget: single ? () => _pickTarget(dhikr) : null,
                  ),
                ] else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      tr(
                        'Count anything you like — no target.',
                        'যা খুশি গুনুন — কোনো লক্ষ্য নেই।',
                      ),
                      key: const ValueKey('tasbih-pron'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: _message == null
              ? const SizedBox(height: 8, width: double.infinity)
              : Padding(
                  key: ValueKey(_message),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    _message!,
                    key: const ValueKey('tasbih-message'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.today(b),
                    ),
                  ),
                ),
        ),
        Expanded(
          child: Semantics(
            button: true,
            label: plan.isFree
                ? tr('Count: $count. Tap to add one.', 'গণনা: ${n(count)}')
                : tr(
                    'Count ${pos.inStep} of ${pos.stepTarget}. Tap to add one.',
                    'গণনা ${n(pos.inStep)} / ${n(pos.stepTarget ?? 0)}',
                  ),
            child: GestureDetector(
              key: const ValueKey('tasbih-tap'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _tap(c),
              child: LayoutBuilder(
                builder: (context, box) {
                  final side = math.max(
                    0.0,
                    math.min(
                      math.min(box.maxWidth - 48, box.maxHeight - 40),
                      300.0,
                    ),
                  );
                  return Center(
                    child: _CounterDial(
                      side: side,
                      count: plan.isFree ? count : pos.inStep,
                      target: pos.stepTarget,
                      rounds: pos.rounds,
                      complete: pos.complete,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The big ring: the count, "/ 33", and how many rounds are finished.
class _CounterDial extends StatelessWidget {
  const _CounterDial({
    required this.side,
    required this.count,
    required this.target,
    required this.rounds,
    required this.complete,
  });
  final double side;
  final int count;
  final int? target;
  final int rounds;
  final bool complete;

  @override
  Widget build(BuildContext context) {
    if (side < 40) return const SizedBox.shrink();
    final b = Theme.of(context).brightness;
    final scheme = Theme.of(context).colorScheme;
    final t = target;
    final value = t == null || t == 0 ? 0.0 : (count / t).clamp(0.0, 1.0);
    final color = AppColors.done(b);
    return SizedBox(
      width: side,
      height: side,
      child: CustomPaint(
        painter: _DialPainter(
          value: value,
          color: color,
          track: color.withValues(alpha: 0.14),
          fill: scheme.surfaceContainerLow,
        ),
        child: Padding(
          padding: EdgeInsets.all(side * 0.14),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  n(count),
                  key: const ValueKey('tasbih-count'),
                  style: TextStyle(
                    fontSize: 64,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: complete ? color : scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  t == null ? tr('free count', 'নিজের মতো') : '/ ${n(t)}',
                  key: const ValueKey('tasbih-target'),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (rounds > 0)
                  Text(
                    tr(
                      '$rounds ${plural(rounds, 'round', 'rounds')} done',
                      '${n(rounds)} বার পূর্ণ',
                    ),
                    key: const ValueKey('tasbih-rounds'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.today(b),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  tr('Tap anywhere here', 'এখানে যেকোনো জায়গায় চাপুন'),
                  style: TextStyle(
                    fontSize: 12,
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

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.value,
    required this.color,
    required this.track,
    required this.fill,
  });
  final double value;
  final Color color, track, fill;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.06;
    final r = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawOval(r, Paint()..color = fill);
    canvas.drawArc(
      r,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (value > 0) {
      canvas.drawArc(
        r,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.value != value || old.color != color || old.fill != fill;
}

/// "Today 120 · in all 4,300" and a small bar for each of the last 7 days.
class _TodayRow extends StatelessWidget {
  const _TodayRow({required this.store});
  final IbadatStore store;

  static String _dayLetter(DateTime d) => isBn
      ? const ['সো', 'ম', 'বু', 'বৃ', 'শু', 'শ', 'র'][d.weekday - 1]
      : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][d.weekday - 1];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final days = store.lastDays(7);
    final top = days.fold<int>(1, (a, d) => math.max(a, d.count));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Today', 'আজ মোট'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  n(store.todayTotal),
                  key: const ValueKey('tasbih-today'),
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.today(b),
                  ),
                ),
                Text(
                  tr(
                    'In all: ${store.lifetime}',
                    'সব মিলিয়ে: ${n(store.lifetime)}',
                  ),
                  key: const ValueKey('tasbih-lifetime'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Row(
            key: const ValueKey('tasbih-week'),
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < days.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Tooltip(
                    message: n(days[i].count),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          key: ValueKey('tasbih-day-$i'),
                          width: 12,
                          height: 4 + 30 * days[i].count / top,
                          decoration: BoxDecoration(
                            color: i == days.length - 1
                                ? AppColors.done(b)
                                : AppColors.done(b).withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 2),
                        SizedBox(
                          width: 18,
                          child: Text(
                            _dayLetter(days[i].day),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: TextStyle(
                              fontSize: 9.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "আজ আস্তাগফিরুল্লাহ: ৩৪০ · ৭ দিনে: ১,২০০" and, for one dhikr, its target with a button to change it.
class _DhikrStats extends StatelessWidget {
  const _DhikrStats({required this.store, required this.dhikr, this.onTarget});
  final IbadatStore store;
  final Dhikr dhikr;
  final VoidCallback? onTarget;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final today = store.dhikrToday(dhikr.id);
    final week = store.dhikrLastDays(dhikr.id, 7);
    final style = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: scheme.onSurfaceVariant,
    );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 2,
      children: [
        Text(
          tr(
            'Today ${dhikr.pronEn}: $today',
            'আজ ${dhikr.pronBn}: ${n(today)}',
          ),
          key: const ValueKey('tasbih-dhikr-today'),
          style: style.copyWith(color: AppColors.today(b)),
        ),
        Text(
          tr('Last 7 days: $week', '৭ দিনে: ${n(week)}'),
          key: const ValueKey('tasbih-dhikr-week'),
          style: style,
        ),
        if (onTarget != null)
          ActionChip(
            key: const ValueKey('tasbih-target-edit'),
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.flag_outlined, size: 16),
            label: Text(
              tr(
                'Target: ${store.targetFor(dhikr)}',
                'লক্ষ্য: ${n(store.targetFor(dhikr))}',
              ),
            ),
            onPressed: onTarget,
          ),
      ],
    );
  }
}

/// Choose a target for one dhikr: 33 / 70 / 100 / 1000 or any number. Pops with the number.
class _TargetSheet extends StatefulWidget {
  const _TargetSheet({required this.dhikr, required this.current});
  final Dhikr dhikr;
  final int current;

  @override
  State<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<_TargetSheet> {
  static const _presets = [33, 70, 100, 1000];
  late final _custom = TextEditingController(
    text: _presets.contains(widget.current) ? '' : n(widget.current),
  );
  String? _err;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _saveCustom() {
    final v = int.tryParse(
      _custom.text.trim().split('').map((c) {
        final i = '০১২৩৪৫৬৭৮৯'.indexOf(c);
        return i < 0 ? c : '$i';
      }).join(),
    );
    if (v == null || v < 1 || v > IbadatStore.kMaxTarget) {
      setState(
        () => _err = tr(
          'Enter a number from 1 to 100,000',
          '১ থেকে ১,০০,০০০ এর মধ্যে একটা সংখ্যা লিখুন',
        ),
      );
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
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
              tr('Target', 'লক্ষ্য কত বার?'),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              widget.dhikr.pron,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _presets)
                  ChoiceChip(
                    key: ValueKey('tasbih-target-$p'),
                    label: Text(n(p)),
                    selected: widget.current == p,
                    onSelected: (_) => Navigator.of(context).pop(p),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tasbih-target-custom'),
                    controller: _custom,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[0-9০-৯]')),
                    ],
                    decoration: InputDecoration(
                      labelText: tr('Other number', 'অন্য সংখ্যা'),
                      errorText: _err,
                    ),
                    onChanged: (_) {
                      if (_err != null) setState(() => _err = null);
                    },
                    onSubmitted: (_) => _saveCustom(),
                  ),
                ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: FilledButton(
                    key: const ValueKey('tasbih-target-save'),
                    onPressed: _saveCustom,
                    child: Text(tr('Set', 'ঠিক করুন')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

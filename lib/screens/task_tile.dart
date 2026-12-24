import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/completed_stats.dart';
import '../utils/dates.dart';
import '../utils/prayer_anchor.dart';
import '../widgets/common.dart';
import 'snooze_sheet.dart';
import 'task_form.dart';
import '../l10n/lang.dart';
import '../utils/task_status.dart';
import '../utils/time_clash.dart';

class TaskCard extends StatelessWidget {
  const TaskCard({
    super.key,
    required this.task,
    required this.busy,
    this.index = 0,
    this.completedStyle = false,
  });
  final Task task;
  final bool busy;
  final int index;

  /// Completed page: shows "Done 9:12 PM" and an on-time / late chip instead of the due label.
  final bool completedStyle;

  Future<void> _toggle() async {
    if (busy) return;
    // done ahead of its day (the bill paid early) is fine: no "only on its day" rule
    HapticFeedback.lightImpact();
    final err = await appState.toggleDone(task);
    if (err != null) showToast(err, error: true);
  }

  Future<void> _reschedule(bool tomorrow) async {
    if (busy) return;
    HapticFeedback.selectionClick();
    final err = await appState.reschedule(task, tomorrow: tomorrow);
    if (err != null) {
      showToast(err, error: true);
      return;
    }
    final moved = appState.taskById(task.id);
    if (moved != null) {
      showToast(
        tr(
          'Moved to ${dueLabel(moved.dueAt, DateTime.now())}',
          '${dueLabel(moved.dueAt, DateTime.now())}-এ সরানো হয়েছে',
        ),
      );
    }
  }

  void _onDismissed() {
    appState.deleteWithUndo(task, onError: (m) => showToast(m, error: true));
    showUndo(
      tr('Deleted "${task.title}"', '"${task.title}" মুছে ফেলা হয়েছে'),
      () => appState.undoDelete(task),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final done = task.completed;
    final missed = task.missedAt(now);
    final section = sectionFor(task.dueAt, missed: missed, now: now);
    final accent = sectionColor(section, Theme.of(context).brightness);
    final tomorrow = section == DaySection.tomorrow && !done;
    final snoozed = task.isSnoozed(now);
    final showSnooze = canSnooze(task, now);

    final tint = missed ? AppColors.rose : (tomorrow ? AppColors.sky : null);
    final base = scheme.surfaceContainerLow;
    final bg = tint == null
        ? base
        : Color.alphaBlend(tint.withValues(alpha: dark ? 0.16 : 0.08), base);
    final border = missed
        ? AppColors.rose.withValues(alpha: 0.45)
        : tomorrow
        ? AppColors.sky.withValues(alpha: 0.45)
        : scheme.outlineVariant.withValues(alpha: 0.6);

    final titleStyle = Theme.of(context).textTheme.titleMedium!.copyWith(
      fontWeight: FontWeight.w700,
      color: done ? scheme.onSurfaceVariant : scheme.onSurface,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: FadeSlideIn(
        index: index,
        child: Dismissible(
          key: ValueKey('dismiss-${task.id}'),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            decoration: BoxDecoration(
              color: AppColors.rose,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(
              Icons.delete_outline_rounded,
              color: Colors.white,
            ),
          ),
          onDismissed: (_) => _onDismissed(),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 300),
            opacity: done ? 0.62 : 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.3 : 0.06),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: bg),
                duration: const Duration(milliseconds: 300),
                builder: (context, color, child) => Material(
                  color: color,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: border),
                  ),
                  child: child,
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: 5,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        color: priorityColor(
                          task.priority,
                          Theme.of(context).brightness,
                        ).withValues(alpha: done ? 0.35 : 1),
                      ),
                    ),
                    InkWell(
                      onTap: () => showTaskForm(context, task: task),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(13, 10, 14, 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _CheckButton(
                              done: done,
                              busy: busy,
                              onTap: _toggle,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 9),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _StrikeText(
                                      text: task.title,
                                      style: titleStyle,
                                      struck: done,
                                    ),
                                    if (task.description != null &&
                                        task.description!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          task.description!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              completedStyle
                                                  ? Icons.task_alt_rounded
                                                  : missed
                                                  ? Icons.warning_amber_rounded
                                                  : Icons.schedule_rounded,
                                              size: 14,
                                              color: done
                                                  ? scheme.onSurfaceVariant
                                                  : accent,
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                completedStyle
                                                    ? doneTimeLabel(task)
                                                    : '${missed ? tr('Missed · ', 'মিস · ') : ''}${dueLabel(task.dueAt, now)}${_anchorSuffix(task)}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: done
                                                      ? scheme.onSurfaceVariant
                                                      : accent,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (task.repeat != 'none')
                                          Icon(
                                            Icons.repeat_rounded,
                                            size: 15,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        if (completedStyle)
                                          _DoneChip(
                                            key: ValueKey(
                                              'done-chip-${task.id}',
                                            ),
                                            late: lateBy(task),
                                          ),
                                        if (!done && task.remindBefore >= 0)
                                          Icon(
                                            Icons.notifications_active_outlined,
                                            size: 15,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        // follow-up ring after the time: "+১০ মি"
                                        if (!done && task.remindAfter > 0)
                                          Text(
                                            remindAfterShort(task.remindAfter),
                                            key: ValueKey(
                                              'remind-after-${task.id}',
                                            ),
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        if (!done &&
                                            !completedStyle &&
                                            hasSameMinuteClash(
                                              task,
                                              appState.tasks,
                                            ))
                                          _SameTimeChip(
                                            key: ValueKey(
                                              'same-time-${task.id}',
                                            ),
                                          ),
                                        AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 250,
                                          ),
                                          transitionBuilder: (c, a) =>
                                              FadeTransition(
                                                opacity: a,
                                                child: ScaleTransition(
                                                  scale: a,
                                                  child: c,
                                                ),
                                              ),
                                          child: snoozed
                                              ? _SnoozeChip(
                                                  key: const ValueKey(
                                                    'snooze-chip',
                                                  ),
                                                  until: task.snoozedUntil!,
                                                )
                                              : const SizedBox.shrink(
                                                  key: ValueKey('no-chip'),
                                                ),
                                        ),
                                      ],
                                    ),
                                    // missed: give it a new time in one tap (a repeat has its next date already)
                                    if (missed &&
                                        !done &&
                                        !completedStyle &&
                                        task.repeat == 'none')
                                      Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: [
                                            if (canRescheduleLaterToday(now))
                                              _RescheduleChip(
                                                key: ValueKey(
                                                  'reschedule-later-${task.id}',
                                                ),
                                                label: tr(
                                                  'Later today',
                                                  'আজ পরে',
                                                ),
                                                onTap: () => _reschedule(false),
                                              ),
                                            _RescheduleChip(
                                              key: ValueKey(
                                                'reschedule-tomorrow-${task.id}',
                                              ),
                                              label: tr('Tomorrow', 'কাল'),
                                              onTap: () => _reschedule(true),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (showSnooze)
                              IconButton(
                                key: ValueKey('snooze-btn-${task.id}'),
                                tooltip: tr(
                                  'Snooze reminder',
                                  'রিমাইন্ডার স্নুজ করুন',
                                ),
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints.tightFor(
                                  width: 36,
                                  height: 36,
                                ),
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  Icons.snooze_rounded,
                                  size: 22,
                                  color: snoozed
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                                onPressed: busy
                                    ? null
                                    : () => showSnoozeSheet(context, task),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "On time" (aqua tint) or "Late by 2 h" (amber) pill on the Completed page.
class _DoneChip extends StatelessWidget {
  const _DoneChip({super.key, required this.late});
  final Duration? late;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final isLate = late != null;
    final (softBg, softFg) = AppColors.softPill(Theme.of(context).brightness);
    final color = isLate
        ? (dark ? AppColors.amber : const Color(0xFFB45309))
        : softFg;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isLate ? color.withValues(alpha: 0.14) : softBg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isLate ? Icons.hourglass_bottom_rounded : Icons.bolt_rounded,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 3),
          Text(
            isLate ? lateLabel(late!) : tr('On time', 'সময়মতো'),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Amber "Snoozed until 10:42 PM" / "স্নুজ · রাত ১০:৪২ পর্যন্ত" pill, shown while a snooze is pending
/// (a snoozed task whose time passed shows this instead of red "মিস").
/// "+10m" / "+১০ মি", "+1h" / "+১ ঘ" — the follow-up reminder on a task card.
String remindAfterShort(int minutes) => minutes % 60 == 0
    ? tr('+${minutes ~/ 60}h', '+${n(minutes ~/ 60)} ঘ')
    : tr('+${minutes}m', '+${n(minutes)} মি');

/// Another pending task is due at exactly the same minute.
class _SameTimeChip extends StatelessWidget {
  const _SameTimeChip({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.warn(Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.event_busy_rounded, size: 12, color: c),
          const SizedBox(width: 4),
          Text(
            tr('Same time', 'একই সময়ে'),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

class _SnoozeChip extends StatelessWidget {
  const _SnoozeChip({super.key, required this.until});
  final DateTime until;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.warn(Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.snooze_rounded, size: 12, color: primary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              tr(
                'Snoozed until ${timeLabel(until)}',
                'স্নুজ · ${timeLabel(until)} পর্যন্ত',
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Round check button. Pops when toggled; shows a small ring spinner while the server call is in flight.
class _CheckButton extends StatelessWidget {
  const _CheckButton({
    required this.done,
    required this.busy,
    required this.onTap,
  });
  final bool done, busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Widget icon = done
        ? Icon(
            Icons.check_circle_rounded,
            key: const ValueKey('done'),
            size: 30,
            color: AppColors.done(
              Theme.of(context).brightness,
            ), // solid BLUE (SKY in dark) with the check cut out
          )
        : Icon(
            Icons.radio_button_unchecked_rounded,
            key: const ValueKey('todo'),
            size: 30,
            color: scheme.outline,
          );

    return Tooltip(
      message: done
          ? tr('Mark as not done', 'এখনো বাকি')
          : tr('Mark as done', 'শেষ হয়েছে'),
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: anim,
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: icon,
              ),
              if (busy)
                SizedBox(
                  width: 36,
                  height: 36,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: done
                        ? AppColors.done(Theme.of(context).brightness)
                        : scheme.primary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Title whose strikethrough draws itself left-to-right when [struck] flips.
class _StrikeText extends StatelessWidget {
  const _StrikeText({
    required this.text,
    required this.style,
    required this.struck,
  });
  final String text;
  final TextStyle style;
  final bool struck;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final tp = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 2,
          ellipsis: '…',
        )..layout(maxWidth: c.maxWidth);
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: struck ? 1 : 0, end: struck ? 1 : 0),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => CustomPaint(
            foregroundPainter: _StrikePainter(
              tp,
              t,
              style.color ?? Colors.grey,
            ),
            child: child,
          ),
          child: Text(
            text,
            style: style,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        );
      },
    );
  }
}

class _StrikePainter extends CustomPainter {
  _StrikePainter(this.tp, this.t, this.color);
  final TextPainter tp;
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final boxes = tp.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: tp.plainText.length),
    );
    for (final b in boxes) {
      final y = (b.top + b.bottom) / 2;
      canvas.drawLine(
        Offset(b.left, y),
        Offset(b.left + (b.right - b.left) * t, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_StrikePainter old) =>
      old.t != t || old.tp.plainText != tp.plainText || old.color != color;
}

/// " · আসরের পরে" for a task tied to a prayer.
String _anchorSuffix(Task t) {
  final a = PrayerAnchor.parse(t.anchor);
  return a == null ? '' : ' · ${a.label}';
}

/// "আজ পরে" / "কাল" on a missed task.
class _RescheduleChip extends StatelessWidget {
  const _RescheduleChip({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ActionChip(
      avatar: Icon(Icons.update_rounded, size: 16, color: scheme.primary),
      label: Text(label),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }
}

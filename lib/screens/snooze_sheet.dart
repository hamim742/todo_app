import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import '../services/snooze.dart';
import '../utils/dates.dart';
import '../l10n/lang.dart';

/// Quick options: minutes and an hour. The user's snooze length is always offered and highlighted.
List<int> snoozeOptions(int preferred) =>
    ({5, 10, 30, 60, preferred}.toList()..sort());

/// Whether a card should offer Snooze: pending, not locked to a future day, and due within a day
/// (or already overdue) — i.e. there is an alarm that is ringing soon or already rang.
bool canSnooze(Task t, DateTime now) =>
    !t.completed &&
    !isFutureDay(t.dueAt, now) &&
    t.dueAt.isBefore(now.add(const Duration(hours: 24)));

Future<void> showSnoozeSheet(BuildContext context, Task task) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _SnoozeSheet(task: task),
  );
}

Future<void> snoozeAndToast(Task task, int minutes) async {
  final err = await appState.snooze(task, minutes);
  if (err != null) {
    showToast(err, error: true);
    return;
  }
  final i = appState.tasks.indexWhere((t) => t.id == task.id);
  final until = i >= 0 ? appState.tasks[i].snoozedUntil : null;
  showToast(
    tr(
      'Snoozed · rings at ${timeLabel(until ?? DateTime.now().add(Duration(minutes: minutes)))}',
      'স্নুজ হয়েছে · আবার বাজবে ${timeLabel(until ?? DateTime.now().add(Duration(minutes: minutes)))}',
    ),
  );
}

class _SnoozeSheet extends StatelessWidget {
  const _SnoozeSheet({required this.task});
  final Task task;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final options = snoozeOptions(appState.snoozeMinutes);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.snooze_rounded, color: scheme.primary),
              const SizedBox(width: 10),
              Text(
                tr('Snooze reminder', 'রিমাইন্ডার স্নুজ'),
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            task.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'The deadline stays the same — only the alarm rings again.',
              'কাজের সময় একই থাকবে — শুধু অ্যালার্মটা আবার বাজবে।',
            ),
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          for (final m in options)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _Option(
                key: ValueKey('snooze-$m'),
                label: snoozeLabel(m),
                sub: tr(
                  'rings at ${timeLabel(now.add(Duration(minutes: m)))}',
                  '${timeLabel(now.add(Duration(minutes: m)))}-এ বাজবে',
                ),
                highlighted: m == appState.snoozeMinutes,
                onTap: () {
                  Navigator.pop(context);
                  snoozeAndToast(task, m);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.label,
    required this.sub,
    required this.highlighted,
    required this.onTap,
  });
  final String label, sub;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: highlighted
          ? scheme.primaryContainer
          : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(
                Icons.alarm_rounded,
                size: 20,
                color: highlighted ? scheme.primary : scheme.secondary,
              ),
              const SizedBox(width: 12),
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15.5,
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  sub,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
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

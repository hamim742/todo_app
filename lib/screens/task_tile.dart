import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import 'task_form.dart';

class TaskTile extends StatelessWidget {
  const TaskTile({super.key, required this.task});
  final Task task;

  static Color _priority(String p) => switch (p) {
        'high' => Colors.redAccent,
        'low' => Colors.lightBlue,
        _ => Colors.amber,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final missed = task.isMissed;
    return Dismissible(
      key: ValueKey(task.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: scheme.error,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => appState.deleteTask(task),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: missed ? scheme.error : scheme.outlineVariant),
        ),
        child: ListTile(
          onTap: () => showTaskForm(context, task: task),
          leading: IconButton(
            icon: Icon(task.completed ? Icons.check_circle : Icons.circle_outlined,
                color: task.completed ? Colors.green : null, size: 28),
            tooltip: task.completed ? 'Mark as not done' : 'Mark as done',
            onPressed: () => appState.setDone(task, !task.completed),
          ),
          title: Text(task.title,
              style: TextStyle(decoration: task.completed ? TextDecoration.lineThrough : null)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${missed ? 'Missed · ' : ''}${DateFormat('EEE, MMM d · h:mm a').format(task.dueAt)}',
                  style: TextStyle(color: missed ? scheme.error : null, fontWeight: missed ? FontWeight.w600 : null),
                ),
                Icon(Icons.circle, size: 9, color: _priority(task.priority)),
                if (task.repeat != 'none') const Icon(Icons.repeat, size: 14),
                if (!task.completed) const Icon(Icons.notifications_active_outlined, size: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

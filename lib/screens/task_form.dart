import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';

const _repeatOptions = <String, String>{
  'none': 'Does not repeat',
  'daily': 'Every day',
  'weekly': 'Every week',
  'monthly': 'Every month',
};

const _remindOptions = <int, String>{
  0: 'At time of task',
  5: '5 minutes before',
  10: '10 minutes before',
  30: '30 minutes before',
  60: '1 hour before',
  1440: '1 day before',
};

Future<void> showTaskForm(BuildContext context, {Task? task}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _TaskForm(task: task),
  );
}

class _TaskForm extends StatefulWidget {
  const _TaskForm({this.task});
  final Task? task;

  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  Task? get _task => widget.task;
  late final _title = TextEditingController(text: _task?.title);
  late final _notes = TextEditingController(text: _task?.description);
  late DateTime _due = _task?.dueAt ?? _defaultDue();
  late int _remind = _remindOptions.containsKey(_task?.remindBefore) ? _task!.remindBefore : 0;
  late String _priority = _task?.priority ?? 'medium';
  late String _repeat = _task?.repeat ?? 'none';
  late String? _goalId = appState.goals.any((g) => g.id == _task?.goalId) ? _task!.goalId : null;
  bool _busy = false;
  String? _error;

  static DateTime _defaultDue() {
    final n = DateTime.now().add(const Duration(hours: 1));
    return DateTime(n.year, n.month, n.day, n.hour);
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_due));
    if (time == null) return;
    setState(() => _due = DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Please enter a title');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final title = _title.text.trim(), notes = _notes.text.trim();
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

  @override
  Widget build(BuildContext context) {
    final goals = appState.goals;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_task == null ? 'New task' : 'Edit task', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            TextField(
              controller: _title,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'What do you need to do?', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.event),
              label: Text(DateFormat('EEE, MMM d, y · h:mm a').format(_due)),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _remind,
              decoration: const InputDecoration(labelText: 'Remind me', border: OutlineInputBorder()),
              items: [for (final e in _remindOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _remind = v ?? 0),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _priority,
              decoration: const InputDecoration(labelText: 'Priority', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'low', child: Text('Low')),
                DropdownMenuItem(value: 'medium', child: Text('Medium')),
                DropdownMenuItem(value: 'high', child: Text('High')),
              ],
              onChanged: (v) => setState(() => _priority = v ?? 'medium'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _repeat,
              decoration: const InputDecoration(labelText: 'Repeat', border: OutlineInputBorder()),
              items: [for (final e in _repeatOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _repeat = v ?? 'none'),
            ),
            if (goals.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _goalId,
                decoration: const InputDecoration(labelText: 'Goal (optional)', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('No goal')),
                  for (final g in goals) DropdownMenuItem<String?>(value: g.id, child: Text(g.title)),
                ],
                onChanged: (v) => setState(() => _goalId = v),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_busy ? 'Saving…' : (_task == null ? 'Save task' : 'Save changes')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

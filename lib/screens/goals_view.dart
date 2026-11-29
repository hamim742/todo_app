import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';

class GoalsView extends StatelessWidget {
  const GoalsView({super.key});

  Future<void> _addGoal(BuildContext context) async {
    final ctrl = TextEditingController();
    DateTime? target;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('New goal'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(labelText: 'Goal')),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.flag_outlined),
                label: Text(target == null ? 'Target date (optional)' : DateFormat.yMMMd().format(target!)),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: DateTime.now().add(const Duration(days: 30)),
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
                  );
                  if (d != null) setState(() => target = d);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (ctrl.text.trim().isNotEmpty) appState.addGoal(ctrl.text.trim(), target);
                Navigator.pop(ctx);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final goals = appState.goals;
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        goals.isEmpty
            ? const Center(child: Text('No goals yet. Tap + to set one.'))
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                children: [
                  for (final g in goals)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(g.title, style: Theme.of(context).textTheme.titleMedium)),
                                IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => appState.deleteGoal(g)),
                              ],
                            ),
                            if (g.targetDate != null)
                              Text('Target: ${DateFormat.yMMMd().format(g.targetDate!)}',
                                  style: Theme.of(context).textTheme.bodySmall),
                            const SizedBox(height: 10),
                            LinearProgressIndicator(value: g.progress / 100, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                            const SizedBox(height: 8),
                            Text.rich(TextSpan(children: [
                              TextSpan(text: '${g.progress}% · ${g.completed} done · ${g.pending} pending · '),
                              TextSpan(
                                text: '${g.missed} missed',
                                style: TextStyle(color: g.missed > 0 ? scheme.error : null, fontWeight: g.missed > 0 ? FontWeight.w600 : null),
                              ),
                            ]), style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            heroTag: 'goal',
            onPressed: () => _addGoal(context),
            icon: const Icon(Icons.add),
            label: const Text('New goal'),
          ),
        ),
      ],
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/models.dart';
import 'goals_view.dart';
import 'task_form.dart';
import 'task_tile.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _index = 0;

  static const _titles = ['Today', 'Upcoming', 'Missed', 'Completed', 'Goals'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-sync (and re-derive "missed") whenever the app comes back to the foreground.
    if (state == AppLifecycleState.resumed) appState.refresh();
  }

  Widget _list(List<Task> tasks, String empty) {
    if (tasks.isEmpty) return ListView(children: [SizedBox(height: 240, child: Center(child: Text(empty)))]);
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      itemCount: tasks.length,
      itemBuilder: (_, i) => TaskTile(task: tasks[i]),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      );

  Widget _todayTab() {
    final today = appState.today, tomorrow = appState.tomorrow;
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        _section('Today'),
        if (today.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Nothing planned for today.')),
        for (final t in today) TaskTile(task: t),
        _section('Tomorrow'),
        if (tomorrow.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Nothing planned for tomorrow yet.')),
        for (final t in tomorrow) TaskTile(task: t),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final missedCount = appState.missed.length;
        final body = switch (_index) {
          0 => _todayTab(),
          1 => _list(appState.upcoming, 'No upcoming tasks. Plan something!'),
          2 => _list(appState.missed, 'Nothing missed. Great job! 🎉'),
          3 => _list(appState.completed, 'No completed tasks yet.'),
          _ => const GoalsView(),
        };
        return Scaffold(
          appBar: AppBar(
            title: Text(_titles[_index]),
            actions: [
              if (appState.loading)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              IconButton(icon: const Icon(Icons.logout), tooltip: 'Log out', onPressed: appState.logout),
            ],
          ),
          body: Column(
            children: [
              if (appState.error != null)
                MaterialBanner(
                  content: Text(appState.error!),
                  actions: [TextButton(onPressed: appState.refresh, child: const Text('Retry'))],
                ),
              Expanded(child: RefreshIndicator(onRefresh: appState.refresh, child: body)),
            ],
          ),
          floatingActionButton: _index == 4
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => showTaskForm(context),
                  icon: const Icon(Icons.add),
                  label: const Text('New task'),
                ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              const NavigationDestination(icon: Icon(Icons.today), label: 'Today'),
              const NavigationDestination(icon: Icon(Icons.upcoming_outlined), label: 'Upcoming'),
              NavigationDestination(
                icon: Badge(isLabelVisible: missedCount > 0, label: Text('$missedCount'), child: const Icon(Icons.alarm_off)),
                label: 'Missed',
              ),
              const NavigationDestination(icon: Icon(Icons.done_all), label: 'Done'),
              const NavigationDestination(icon: Icon(Icons.flag_outlined), label: 'Goals'),
            ],
          ),
        );
      },
    );
  }
}

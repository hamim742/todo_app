import 'package:app/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('repeat defaults to none and parses when present', () {
    final base = {'id': '1', 'title': 't', 'dueAt': DateTime.now().toUtc().toIso8601String(), 'status': 'pending'};
    expect(Task.fromJson(base).repeat, 'none');
    expect(Task.fromJson({...base, 'repeat': 'weekly'}).repeat, 'weekly');
  });

  Task make({required DateTime due, bool completed = false}) => Task.fromJson({
        'id': '1',
        'title': 't',
        'dueAt': due.toUtc().toIso8601String(),
        'remindBefore': 10,
        'status': completed ? 'completed' : 'pending',
      });

  test('pending task in the past is missed', () {
    expect(make(due: DateTime.now().subtract(const Duration(hours: 1))).isMissed, isTrue);
  });

  test('completed or future task is not missed', () {
    expect(make(due: DateTime.now().subtract(const Duration(hours: 1)), completed: true).isMissed, isFalse);
    expect(make(due: DateTime.now().add(const Duration(hours: 1))).isMissed, isFalse);
  });

  test('ringAt is remindBefore minutes before dueAt', () {
    final due = DateTime.now().add(const Duration(hours: 2));
    final t = make(due: due);
    expect(due.difference(t.ringAt).inMinutes, 10);
  });
}

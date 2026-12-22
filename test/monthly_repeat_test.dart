import 'package:app/models/models.dart';
import 'package:app/utils/repeat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the 31st goes to Feb 28 and comes back to Mar 31', () {
    final jan = DateTime(2027, 1, 31, 9);
    final feb = advanceRepeat(jan, 'monthly', const [], 31);
    expect(feb, DateTime(2027, 2, 28, 9));
    expect(
      advanceRepeat(feb, 'monthly', const [], 31),
      DateTime(2027, 3, 31, 9),
    );
    expect(
      advanceRepeat(DateTime(2027, 3, 31, 9), 'monthly', const [], 31),
      DateTime(2027, 4, 30, 9),
    );
  });

  test('a late-night monthly task stays on its local day (no UTC drift)', () {
    var d = DateTime(2027, 3, 1, 0, 30);
    for (var i = 0; i < 12; i++) {
      d = advanceRepeat(d, 'monthly', const [], 1);
      expect(d.day, 1);
      expect(d.hour, 0);
      expect(d.minute, 30);
    }
    expect(d, DateTime(2028, 3, 1, 0, 30));
  });

  test('December rolls into January; yearly Feb 29 → Feb 28 → back to 29', () {
    expect(
      advanceRepeat(DateTime(2027, 12, 15, 8), 'monthly'),
      DateTime(2028, 1, 15, 8),
    );
    final y1 = advanceRepeat(DateTime(2028, 2, 29, 7), 'yearly', const [], 29);
    expect(y1, DateTime(2029, 2, 28, 7));
    expect(
      advanceRepeat(DateTime(2031, 2, 28, 7), 'yearly', const [], 29),
      DateTime(2032, 2, 29, 7),
    );
  });

  test('upcoming occurrences pass the series day through', () {
    final next = upcomingOccurrences(
      DateTime(2027, 1, 31, 9),
      'monthly',
      DateTime(2027, 1, 31, 10),
      monthDay: 31,
      count: 3,
      within: const Duration(days: 100),
    );
    expect(next, [
      DateTime(2027, 2, 28, 9),
      DateTime(2027, 3, 31, 9),
      DateTime(2027, 4, 30, 9),
    ]);
  });

  test('the series day survives JSON and copyWith', () {
    final t = Task.fromJson({
      'id': 'a',
      'title': 'Rent',
      'dueAt': '2027-02-28T03:00:00.000Z',
      'remindBefore': 0,
      'priority': 'medium',
      'status': 'pending',
      'repeat': 'monthly',
      'repeatMonthDay': 31,
    });
    expect(t.repeatMonthDay, 31);
    expect(t.copyWith(title: 'Rent!').repeatMonthDay, 31);
    expect(Task.fromJson(t.toJson()..['id'] = 'a').repeatMonthDay, 31);
  });
}

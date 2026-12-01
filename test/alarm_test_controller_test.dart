import 'dart:convert';

import 'package:app/services/alarm_test.dart';
import 'package:app/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alarm_fakes.dart';

void main() {
  late SharedPreferences prefs;
  late DateTime now;
  late FakeAlarmBackend backend;
  late AlarmTestController c;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 12, 2, 10);
    backend = FakeAlarmBackend(() => now);
    c = AlarmTestController(prefs: prefs, backend: backend, clock: () => now);
    await c.load();
  });

  test(
    'starting schedules a real alarm about a minute ahead and counts down',
    () async {
      expect(c.phase, AlarmTestPhase.idle);
      expect(await c.start(), isTrue);
      expect(backend.scheduled, [const Duration(minutes: 1)]);
      expect(c.phase, AlarmTestPhase.waiting);
      expect(c.secondsLeft, 60);
      now = now.add(const Duration(seconds: 45));
      expect(c.secondsLeft, 15);
      // remembered, so a sync that clears all notifications can put it back (see NotificationService.syncReminders)
      expect(prefs.getInt(kAlarmTestAtKey), isNotNull);
    },
  );

  test('starting twice does nothing', () async {
    await c.start();
    expect(await c.start(), isFalse);
    expect(backend.scheduled, hasLength(1));
  });

  test('cancel stops it and records nothing', () async {
    await c.start();
    await c.cancel();
    expect(backend.cancels, 1);
    expect(c.phase, AlarmTestPhase.idle);
    expect(c.history, isEmpty);
    expect(prefs.getInt(kAlarmTestAtKey), isNull);
  });

  test('not yet due → nothing is decided', () async {
    await c.start();
    backend.wasDelivered = true; // even if it somehow shows early
    now = now.add(const Duration(seconds: 30));
    await c.check();
    expect(c.phase, AlarmTestPhase.waiting);
    expect(c.history, isEmpty);
  });

  test('the notification was seen after it was due → "Alarm worked"', () async {
    await c.start();
    now = now.add(const Duration(seconds: 61));
    backend.wasDelivered = true;
    await c.check();
    expect(c.phase, AlarmTestPhase.idle);
    expect(c.last?.ok, isTrue);
    expect(prefs.getInt(kAlarmTestAtKey), isNull);
  });

  test('not seen: wait a little, then ask the user', () async {
    await c.start();
    now = now.add(const Duration(seconds: 65));
    await c.check();
    expect(c.phase, AlarmTestPhase.waiting, reason: 'inside the grace period');
    now = now.add(const Duration(seconds: 30));
    await c.check();
    expect(c.phase, AlarmTestPhase.needsAnswer);
    expect(c.history, isEmpty);
  });

  test('"Yes, it rang" is recorded as worked, "No" as failed', () async {
    await c.start();
    now = now.add(const Duration(minutes: 2));
    await c.check();
    await c.answer(true);
    expect(c.last?.ok, isTrue);
    expect(c.phase, AlarmTestPhase.idle);

    await c.start();
    now = now.add(const Duration(minutes: 2));
    await c.check();
    await c.answer(false);
    expect(c.last?.ok, isFalse);
    expect(c.history.map((r) => r.ok), [false, true], reason: 'newest first');
  });

  test(
    'only the last five results are kept, and they survive a restart',
    () async {
      for (var i = 0; i < 7; i++) {
        await c.start();
        now = now.add(const Duration(minutes: 2));
        await c.check();
        await c.answer(i.isEven);
        now = now.add(const Duration(minutes: 1));
      }
      expect(c.history, hasLength(5));
      final again = AlarmTestController(
        prefs: prefs,
        backend: backend,
        clock: () => now,
      );
      await again.load();
      expect(again.history.map((r) => r.ok), c.history.map((r) => r.ok));
      expect(
        (jsonDecode(prefs.getString(AlarmTestController.kHistoryKey)!) as List),
        hasLength(5),
      );
    },
  );

  test('a test left waiting while the app was closed is picked up on the next open', () async {
    await c.start();
    now = now.add(
      const Duration(minutes: 3),
    ); // app closed, alarm rang (or not)
    backend.wasDelivered = true;
    final reopened = AlarmTestController(
      prefs: prefs,
      backend: backend,
      clock: () => now,
    );
    await reopened.load();
    expect(reopened.last?.ok, isTrue);
    expect(reopened.phase, AlarmTestPhase.idle);
  });

  test('a phone that cannot ring alarms is reported, not scheduled', () async {
    backend.available = false;
    expect(await c.start(), isFalse);
    expect(c.unavailable, isTrue);
    expect(c.phase, AlarmTestPhase.idle);
  });

  test('corrupt saved history is ignored', () async {
    await prefs.setString(AlarmTestController.kHistoryKey, '{not json');
    final again = AlarmTestController(
      prefs: prefs,
      backend: backend,
      clock: () => now,
    );
    await again.load();
    expect(again.history, isEmpty);
  });
}

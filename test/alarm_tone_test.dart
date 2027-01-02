import 'dart:io';

import 'package:app/screens/alarm_tone_screen.dart';
import 'package:app/services/alarm_sounds.dart';
import 'package:app/services/notification_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSounds extends AlarmSounds {
  final played = <String?>[];

  @override
  bool get supported => true;

  @override
  Future<({List<AlarmTone> tones, bool canPickFile})> list() async => (
    tones: [
      (uri: 'content://media/1', title: 'Argon'),
      (uri: 'content://media/2', title: 'Carbon'),
    ],
    canPickFile: true,
  );

  @override
  Future<void> play(String? uri) async => played.add(uri);

  @override
  Future<void> stop() async {}

  @override
  Future<({AlarmTone? tone, String? error})> pickFile() async =>
      (tone: (uri: 'content://media/99', title: 'My song'), error: null);
}

const _plain = (uri: null, name: null, vibrate: true);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    alarmSound = _plain;
  });
  tearDown(() => alarmSound = _plain);

  test('each tone and vibration choice has its own alarm channel', () {
    final ids = {
      alarmChannelId(_plain),
      alarmChannelId((uri: null, name: null, vibrate: false)),
      alarmChannelId((uri: 'content://media/1', name: 'a', vibrate: true)),
      alarmChannelId((uri: 'content://media/2', name: 'b', vibrate: true)),
    };
    expect(ids.length, 4);
    expect(ids.every((id) => id.startsWith('task_alarm_')), isTrue);
  });

  test('every built-in tone has its sound file', () {
    expect(appTones, hasLength(8));
    for (final t in appTones) {
      final name = t.uri.split('/').last;
      expect(
        File('android/app/src/main/res/raw/$name.wav').existsSync(),
        isTrue,
        reason: name,
      );
    }
  });

  test('alarms use the chosen tone and vibration', () {
    alarmSound = (uri: 'content://media/1', name: 'Argon', vibrate: false);
    final a = alarmDetails(10).android!;
    expect(
      (a.sound! as UriAndroidNotificationSound).sound,
      'content://media/1',
    );
    expect(a.enableVibration, isFalse);
    expect(a.channelId, alarmChannelId());
    expect(ramadanDetails().android!.enableVibration, isFalse);

    alarmSound = _plain;
    final d = alarmDetails(10).android!;
    expect((d.sound! as UriAndroidNotificationSound).sound, kSystemAlarmSound);
    expect(d.enableVibration, isTrue);
  });

  testWidgets('pick a phone tone or a song from files; both are saved', (
    tester,
  ) async {
    final real = AlarmSounds.instance;
    final fake = _FakeSounds();
    AlarmSounds.instance = fake;
    addTearDown(() => AlarmSounds.instance = real);
    await tester.pumpWidget(const MaterialApp(home: AlarmToneScreen()));
    await tester.pumpAndSettle();

    // a tone that comes with the app
    await tester.tap(find.text('Marimba'));
    await tester.pumpAndSettle();
    expect(alarmSound.uri, endsWith('/raw/tone_marimba'));
    expect(alarmToneLabel(), 'Marimba');
    fake.played.clear();

    await tester.scrollUntilVisible(find.text('Carbon'), 200);
    await tester.ensureVisible(find.text('Carbon'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Carbon'));
    await tester.pumpAndSettle();
    expect(alarmSound.uri, 'content://media/2');
    expect(fake.played, ['content://media/2']);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('tone-pick-file')),
      -200,
    );
    await tester.tap(find.byKey(const ValueKey('tone-pick-file')));
    await tester.pumpAndSettle();
    expect(alarmSound.name, 'My song');
    expect(find.byKey(const ValueKey('tone-own')), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(readAlarmSound(prefs).uri, 'content://media/99');

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('tone-default')),
      -200,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('tone-default')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tone-default')));
    await tester.pumpAndSettle();
    expect(alarmSound.uri, isNull);
    expect(prefs.getString(kAlarmSoundKey), isNull);
  });
}

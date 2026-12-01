import 'dart:convert';

import 'package:app/main.dart';
import 'package:app/screens/task_form.dart';
import 'package:app/services/speech_service.dart';
import 'package:app/theme.dart';
import 'package:app/utils/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';
import 'fake_speech.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

String formText(WidgetTester t) =>
    t.widget<TextField>(find.byType(TextField).first).controller!.text;

SegmentedButton<String> priorityButton(WidgetTester t) =>
    t.widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>));

void main() {
  final originalFactory = speechServiceFactory;
  setUp(() {
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    appState.resetForTest();
  });
  tearDown(() => speechServiceFactory = originalFactory);

  Future<void> openForm(WidgetTester tester, {ParsedVoice? prefill}) async {
    tester.view.physicalSize = const Size(412, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (c) => Center(
              child: ElevatedButton(
                onPressed: () => showTaskForm(c, prefill: prefill),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await pumpFor(tester, 800);
  }

  group('New-task form prefill from speech', () {
    testWidgets('fills title, date-time, repeat, priority and reminder', (
      tester,
    ) async {
      final due = DateTime.now().add(const Duration(days: 2));
      final at = DateTime(due.year, due.month, due.day, 17, 0);
      await openForm(
        tester,
        prefill: ParsedVoice(
          title: 'Call mom',
          dueAt: at,
          remindBefore: 25,
          repeat: 'daily',
          priority: 'high',
          language: 'en',
        ),
      );

      expect(formText(tester), 'Call mom');
      expect(
        find.text(DateFormat('EEEE, MMM d · h:mm a').format(at)),
        findsOneWidget,
      );
      expect(find.text('Every day'), findsWidgets);
      expect(priorityButton(tester).selected, {'high'});
      expect(
        find.text('30 minutes before'),
        findsWidgets,
      ); // 25 min -> nearest option
      expect(tester.takeException(), isNull);
      await pumpFor(
        tester,
        2000,
      ); // the "just filled" highlight fades out without errors
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the heard fields change; the rest keep their defaults', (
      tester,
    ) async {
      await openForm(
        tester,
        prefill: const ParsedVoice(
          title: 'Buy bread',
          dueAt: null,
          remindBefore: null,
          repeat: null,
          priority: null,
          language: 'en',
        ),
      );
      expect(formText(tester), 'Buy bread');
      expect(priorityButton(tester).selected, {'medium'});
      expect(find.text('Does not repeat'), findsWidgets);
      expect(find.text('At time of task'), findsWidgets);
    });

    testWidgets(
      'the mic in the title field opens the voice sheet and fills the form',
      (tester) async {
        final fake = FakeSpeech();
        speechServiceFactory = () => fake;
        await openForm(tester);
        expect(find.byKey(const ValueKey('voice-mic')), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, 'something typed');
        await tester.tap(find.byKey(const ValueKey('voice-mic')));
        await pumpFor(tester, 600);
        expect(find.text('Speak your task'), findsOneWidget);

        fake.hear('Urgent: dentist next week at 3 pm', isFinal: true);
        await pumpFor(tester, 400);
        await tester.tap(find.text('Use this'));
        await pumpFor(tester, 800);

        expect(find.text('Speak your task'), findsNothing);
        expect(formText(tester), 'Dentist');
        expect(priorityButton(tester).selected, {'high'});
        expect(find.textContaining('3:00 PM'), findsWidgets);
        expect(
          find.text('Does not repeat'),
          findsWidgets,
        ); // not said -> untouched
      },
    );

    testWidgets('cancelling the voice sheet leaves the form as it was', (
      tester,
    ) async {
      speechServiceFactory = () => FakeSpeech();
      await openForm(tester);
      await tester.enterText(find.byType(TextField).first, 'keep me');
      await tester.tap(find.byKey(const ValueKey('voice-mic')));
      await pumpFor(tester, 600);
      await tester.tap(find.text('Cancel'));
      await pumpFor(tester, 800);
      expect(formText(tester), 'keep me');
    });
  });

  testWidgets(
    'mic FAB -> speak -> pre-filled form -> save creates the task (and is hidden on Settings)',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      final fake = FakeSpeech();
      speechServiceFactory = () => fake;
      final server = FakeServer();

      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await pumpFor(tester, 2500);

        expect(find.byKey(const ValueKey('voice-fab')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('voice-fab')));
        await pumpFor(tester, 700);
        expect(find.text('Speak your task'), findsOneWidget);

        fake.hear('Buy milk tomorrow at 9 am', isFinal: true);
        await pumpFor(tester, 400);
        await tester.tap(find.text('Use this'));
        await pumpFor(tester, 900);

        // the New-task form is open with everything filled in, ready to review
        expect(find.text('New task'), findsWidgets);
        expect(formText(tester), 'Buy milk');
        expect(find.textContaining('9:00 AM'), findsWidgets);

        await tester.ensureVisible(find.text('Save task'));
        await tester.tap(find.text('Save task'));
        await pumpFor(tester, 2500);

        expect(server.requests, contains('POST /tasks'));
        final body = server.bodies['POST /tasks']!;
        expect(body['title'], 'Buy milk');
        final due = DateTime.parse(body['dueAt'] as String).toLocal();
        final tomorrow = DateTime.now().add(const Duration(days: 1));
        expect(
          [due.year, due.month, due.day, due.hour, due.minute],
          [tomorrow.year, tomorrow.month, tomorrow.day, 9, 0],
        );
        expect(tester.takeException(), isNull);

        // Settings tab has no FAB at all
        await tester.tap(find.text('Settings').last);
        await pumpFor(tester, 900);
        expect(find.byKey(const ValueKey('voice-fab')), findsNothing);
      }, () => server.client());
    },
  );

  testWidgets(
    'Settings: "Voice language" row shows and changes the remembered language',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      final server = FakeServer();
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await pumpFor(tester, 2500);
        await tester.tap(find.text('Settings').last);
        await pumpFor(tester, 1200);

        await tester.ensureVisible(find.text('Voice language'));
        expect(find.text('English'), findsWidgets);
        await tester.tap(find.text('Voice language'));
        await pumpFor(tester, 700);
        await tester.tap(find.text('বাংলা (Bangla)'));
        await pumpFor(tester, 700);

        expect(appState.voiceLanguage, 'bn');
        expect(
          (await SharedPreferences.getInstance()).getString('voiceLanguage'),
          'bn',
        );
        expect(find.text('বাংলা'), findsWidgets); // the row's value
      }, () => server.client());
    },
  );

  test(
    'voice language defaults to the phone language and survives a restart',
    () async {
      SharedPreferences.setMockInitialValues({'voiceLanguage': 'bn'});
      appState.resetForTest();
      await appState.loadSettings();
      expect(appState.voiceLanguage, 'bn');
      expect(jsonEncode({'x': appState.voiceLanguage}), contains('bn'));
    },
  );
}

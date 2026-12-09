import 'package:app/main.dart';
import 'package:app/screens/task_form.dart';
import 'package:app/screens/voice_sheet.dart';
import 'package:app/services/speech_service.dart';
import 'package:app/theme.dart';
import 'package:app/utils/voice_parser.dart';
import 'package:app/utils/voice_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_speech.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// A sheet whose clock the test drives, so "4 seconds of silence" doesn't need 4 real seconds.
class Rig {
  Rig(this.tester, this.fake);
  final WidgetTester tester;
  final FakeSpeech fake;
  DateTime t = DateTime(2026, 12, 1, 10);
  bool typeInsteadTapped = false;
  ParsedVoice? result;

  DateTime now() => t;

  Future<void> open() async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showModalBottomSheet<ParsedVoice>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    useSafeArea: true,
                    builder: (_) => VoiceSheet(
                      service: fake,
                      clock: now,
                      onTypeInstead: () => typeInsteadTapped = true,
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await pumpFor(tester, 600);
  }

  /// Advances the fake clock by [ms] and lets the sheet's own timers run, feeding the level meter.
  Future<void> elapse(
    int ms, {
    double? level,
    List<double>? levels,
    int everyMs = 500,
  }) async {
    var i = 0;
    for (var spent = 0; spent < ms; spent += everyMs) {
      t = t.add(Duration(milliseconds: everyMs));
      if (levels != null) {
        fake.level(0.3, raw: levels[i++ % levels.length]);
      } else if (level != null) {
        fake.level(0.1, raw: level);
      }
      await tester.pump(Duration(milliseconds: everyMs));
    }
  }
}

const noMatch = 'error_no_match';
const didntCatch =
    'Didn’t hear anything. Tap the mic once, speak, then tap again when done.';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appState.resetForTest();
  });

  testWidgets(
    'listens with a generous first pause, a short one after words, and a 45 s cap',
    (tester) async {
      final fake = FakeSpeech();
      await Rig(tester, fake).open();
      expect(fake.lastPauseFor, SpeechPausePolicy.initialPause);
      expect(
        fake.lastPauseFor,
        greaterThanOrEqualTo(const Duration(seconds: 8)),
      );
      expect(fake.lastPauseAfterWords, SpeechPausePolicy.afterWordsPause);
      expect(fake.lastListenFor, const Duration(seconds: 45));
    },
  );

  group('silent retry', () {
    testWidgets(
      'a first-attempt no-match is retried quietly and the retry works',
      (tester) async {
        final fake = FakeSpeech();
        final rig = Rig(tester, fake);
        await rig.open();

        fake.issue(SpeechIssue.noSpeech, noMatch);
        await rig.elapse(500);
        expect(fake.starts, 2, reason: 'restarted by itself');
        expect(
          find.text(didntCatch),
          findsNothing,
          reason: 'the user never saw an error',
        );
        expect(find.text('Listening… go ahead'), findsOneWidget);

        fake.hear('Call mom tomorrow at 5 pm', isFinal: true);
        await pumpFor(tester, 400);
        expect(find.text('Got it — check the details below'), findsOneWidget);
        expect(find.text(didntCatch), findsNothing);
      },
    );

    testWidgets('error_client is retried too', (tester) async {
      final fake = FakeSpeech();
      final rig = Rig(tester, fake);
      await rig.open();
      fake.issue(SpeechIssue.client, 'error_client');
      await rig.elapse(500);
      expect(fake.starts, 2);
      expect(find.text('Listening… go ahead'), findsOneWidget);
    });

    testWidgets(
      'when the retry fails too: the message, the raw code and the fallbacks',
      (tester) async {
        final fake = FakeSpeech();
        final rig = Rig(tester, fake);
        await rig.open();
        fake.issue(SpeechIssue.noSpeech, noMatch);
        await rig.elapse(500);
        fake.issue(SpeechIssue.noSpeech, noMatch);
        await pumpFor(tester, 300);

        expect(fake.starts, 2, reason: 'only ONE automatic retry');
        expect(find.text(didntCatch), findsOneWidget);
        expect(find.byKey(const ValueKey('voice-detail')), findsOneWidget);
        expect(
          tester
              .widget<SelectableText>(
                find.byKey(const ValueKey('voice-detail')),
              )
              .data,
          'Details: error_no_match',
        );
        expect(find.text('Type it instead'), findsOneWidget);
        expect(
          find.text('Tip: tap the microphone on your keyboard'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Use this'),
              )
              .onPressed,
          isNull,
        );
      },
    );

    testWidgets('no retry once words were heard, or after the 6 s window', (
      tester,
    ) async {
      final fake = FakeSpeech();
      final rig = Rig(tester, fake);
      await rig.open();
      fake.hear('buy', isFinal: false);
      await pumpFor(tester, 100);
      fake.issue(SpeechIssue.noSpeech, noMatch);
      await pumpFor(tester, 400);
      expect(fake.starts, 1, reason: 'words were heard: keep them, no restart');
      expect(find.text('Got it — check the details below'), findsOneWidget);

      // a fresh session that fails late (after 7 s) is not a first-attempt hiccup
      await tester.tap(find.text('Try again'));
      await pumpFor(tester, 400);
      rig.t = rig.t.add(const Duration(seconds: 7));
      fake.issue(SpeechIssue.noSpeech, noMatch);
      await pumpFor(tester, 400);
      expect(fake.starts, 2);
      expect(find.text(didntCatch), findsOneWidget);
    });

    testWidgets('a "done" with no words is also retried once, then reported', (
      tester,
    ) async {
      final fake = FakeSpeech();
      final rig = Rig(tester, fake);
      await rig.open();
      fake.done();
      await rig.elapse(500);
      expect(fake.starts, 2);
      fake.done();
      await pumpFor(tester, 300);
      expect(find.text(didntCatch), findsOneWidget);
    });

    testWidgets(
      'a late "done" from the cancelled session cannot end the retry',
      (tester) async {
        final fake = FakeSpeech();
        final rig = Rig(tester, fake);
        await rig.open();
        fake.issue(SpeechIssue.noSpeech, noMatch);
        fake.done(); // Android flushes the old session's "done" right after its error
        await rig.elapse(500);
        expect(fake.starts, 2);
        expect(find.text('Listening… go ahead'), findsOneWidget);
        expect(find.text(didntCatch), findsNothing);
      },
    );
  });

  group('no sound reaching the microphone', () {
    testWidgets(
      'a flat level for 2+ seconds shows the specific help (emulator + phone tips)',
      (tester) async {
        final fake = FakeSpeech();
        final rig = Rig(tester, fake);
        await rig.open();
        await rig.elapse(5000, level: -2.0);
        await pumpFor(tester, 300);

        expect(
          find.text('No sound is reaching the microphone.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Virtual microphone uses host audio input'),
          findsOneWidget,
        );
        expect(find.textContaining('Extended controls'), findsOneWidget);
        expect(
          find.textContaining('muted or used by another app'),
          findsOneWidget,
        );
        expect(find.text('Type it instead'), findsOneWidget);
        expect(
          fake.cancels,
          greaterThanOrEqualTo(2),
          reason: 'the recogniser was stopped',
        );
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Use this'),
              )
              .onPressed,
          isNull,
        );

        await tester.tap(find.text('Try again'));
        await pumpFor(tester, 400);
        expect(find.text('Listening… go ahead'), findsOneWidget);
      },
    );

    testWidgets('a moving level never triggers it', (tester) async {
      final fake = FakeSpeech();
      final rig = Rig(tester, fake);
      await rig.open();
      await rig.elapse(7000, levels: [-2, 6, 1, 9, -1, 4]);
      expect(find.text('No sound is reaching the microphone.'), findsNothing);
      expect(find.text('Listening… go ahead'), findsOneWidget);
    });

    testWidgets('once words arrive the check stops, whatever the level does', (
      tester,
    ) async {
      final fake = FakeSpeech();
      final rig = Rig(tester, fake);
      await rig.open();
      await rig.elapse(1200, level: -2.0);
      fake.hear('hello', isFinal: false);
      await rig.elapse(5000, level: -2.0);
      expect(find.text('No sound is reaching the microphone.'), findsNothing);
    });

    testWidgets(
      'a dead microphone is reported promptly (≈2 s) instead of looping retries / "didn\'t catch that"',
      (tester) async {
        final fake = FakeSpeech();
        final rig = Rig(tester, fake);
        await rig.open();
        await rig.elapse(3000, level: -2.0);
        expect(
          find.text('No sound is reaching the microphone.'),
          findsOneWidget,
        );
        expect(
          fake.starts,
          1,
          reason: 'no pointless retry when the level is flat',
        );
      },
    );

    testWidgets(
      'an EMPTY FINAL result (what Android sends after a silent session) is checked too',
      (tester) async {
        final fake = FakeSpeech();
        final rig = Rig(tester, fake);
        await rig.open();
        await rig.elapse(
          1200,
          level: -2.0,
        ); // flat, but not long enough for the live check yet
        rig.t = rig.t.add(const Duration(milliseconds: 1000)); // 2.2 s in
        fake.hear('', isFinal: true);
        await pumpFor(tester, 300);
        expect(
          find.text('No sound is reaching the microphone.'),
          findsOneWidget,
        );
        expect(
          find.text(
            "Didn’t hear anything. Tap the mic once, speak, then tap again when done.",
          ),
          findsNothing,
        );
        expect(fake.starts, 1, reason: 'a dead mic is not retried');
      },
    );
  });

  group('Details line + every error offers typing', () {
    for (final c in [
      (
        SpeechIssue.network,
        'error_network',
        'The speech service needs an internet connection. Check your connection and try again.',
      ),
      (
        SpeechIssue.busy,
        'error_recognizer_busy',
        'The microphone is busy. Close other apps using it and try again.',
      ),
      (
        SpeechIssue.audio,
        'error_audio',
        "The microphone couldn't be opened. Close other apps using it and try again.",
      ),
    ]) {
      testWidgets(
        '${c.$2}: friendly message, the raw code (selectable), typing offered, no retry',
        (tester) async {
          final fake = FakeSpeech();
          final rig = Rig(tester, fake);
          await rig.open();
          fake.issue(c.$1, c.$2);
          await pumpFor(tester, 300);
          expect(find.text(c.$3), findsOneWidget);
          expect(
            tester
                .widget<SelectableText>(
                  find.byKey(const ValueKey('voice-detail')),
                )
                .data,
            'Details: ${c.$2}',
          );
          expect(find.text('Type it instead'), findsOneWidget);
          expect(fake.starts, 1, reason: '${c.$2} is not retried');
        },
      );
    }

    testWidgets('client error after the retry: friendly message', (
      tester,
    ) async {
      final fake = FakeSpeech();
      final rig = Rig(tester, fake);
      await rig.open();
      fake.issue(SpeechIssue.client, 'error_client');
      await rig.elapse(500);
      fake.issue(SpeechIssue.client, 'error_client');
      await pumpFor(tester, 300);
      expect(
        find.text(
          "The speech service didn't respond. Tap the mic to try again.",
        ),
        findsOneWidget,
      );
      expect(find.text('Type it instead'), findsOneWidget);
    });

    testWidgets('permission denied offers typing', (tester) async {
      final fake = FakeSpeech()..init = SpeechInit.permissionDenied;
      await Rig(tester, fake).open();
      expect(find.text('Microphone permission needed'), findsOneWidget);
      expect(find.text('Type it instead'), findsOneWidget);
    });

    testWidgets('"voice input isn\'t available" offers typing', (tester) async {
      final fake = FakeSpeech()..init = SpeechInit.unavailable;
      await Rig(tester, fake).open();
      expect(find.text('Voice input isn’t available'), findsOneWidget);
      expect(find.text('Type it instead'), findsOneWidget);
    });

    testWidgets('Bangla not installed offers typing (and English)', (
      tester,
    ) async {
      await appState.setVoiceLanguage('bn');
      final fake = FakeSpeech()..locales = ['en_US'];
      await Rig(tester, fake).open();
      fake.issue(
        SpeechIssue.languageUnavailable,
        'error_language_not_supported',
      );
      await pumpFor(tester, 300);
      expect(
        find.text('Bangla voice isn’t available on this phone'),
        findsOneWidget,
      );
      expect(find.text('Type it instead'), findsOneWidget);
      expect(find.text('Use English'), findsOneWidget);
    });

    testWidgets('the button is absent while listening or after a good result', (
      tester,
    ) async {
      final fake = FakeSpeech();
      final rig = Rig(tester, fake);
      await rig.open();
      expect(find.text('Type it instead'), findsNothing);
      fake.hear('Buy milk', isFinal: true);
      await pumpFor(tester, 300);
      expect(find.text('Type it instead'), findsNothing);
    });

    testWidgets('Type it instead closes the sheet and reports the choice', (
      tester,
    ) async {
      final fake = FakeSpeech();
      final rig = Rig(tester, fake);
      await rig.open();
      fake.issue(SpeechIssue.permission, 'error_insufficient_permissions');
      await pumpFor(tester, 300);
      await tester.tap(find.text('Type it instead'));
      await pumpFor(tester, 600);
      expect(find.text('Speak your task'), findsNothing);
      expect(rig.typeInsteadTapped, isTrue);
      expect(rig.result, isNull);
    });
  });

  group('showVoiceSheet + the task form', () {
    final originalFactory = speechServiceFactory;
    tearDown(() => speechServiceFactory = originalFactory);

    Future<void> openForm(WidgetTester tester) async {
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
                  onPressed: () => showTaskForm(c),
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

    testWidgets(
      'Type it instead from the mic in the form focuses the title field',
      (tester) async {
        final fake = FakeSpeech()..init = SpeechInit.unavailable;
        speechServiceFactory = () => fake;
        await openForm(tester);
        // move the focus away from the title first
        await tester.tap(find.widgetWithText(TextField, 'Notes (optional)'));
        await pumpFor(tester, 200);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .focusNode!
              .hasFocus,
          isFalse,
        );

        await tester.tap(find.byKey(const ValueKey('voice-mic')));
        await pumpFor(tester, 700);
        expect(find.text('Voice input isn’t available'), findsOneWidget);
        await tester.tap(find.text('Type it instead'));
        await pumpFor(tester, 900);

        expect(find.text('Speak your task'), findsNothing);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .focusNode!
              .hasFocus,
          isTrue,
          reason: 'ready for the keyboard mic',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}

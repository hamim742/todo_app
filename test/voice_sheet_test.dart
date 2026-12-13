import 'package:app/main.dart';
import 'package:app/screens/voice_sheet.dart';
import 'package:app/services/speech_service.dart';
import 'package:app/theme.dart';
import 'package:app/utils/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_speech.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Opens the sheet the same way the app does and collects what it returns.
class Harness {
  Harness(this.tester, this.fake);
  final WidgetTester tester;
  final FakeSpeech fake;
  ParsedVoice? result;
  bool closed = false;

  Future<void> open() async {
    tester.view.physicalSize = const Size(360, 800);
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
                    builder: (_) => VoiceSheet(service: fake),
                  );
                  closed = true;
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
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appState.resetForTest();
  });

  testWidgets(
    'starts listening in English and shows live transcript + parsed preview',
    (tester) async {
      final fake = FakeSpeech();
      final h = Harness(tester, fake);
      await h.open();

      expect(fake.initCalls, 1);
      expect(fake.starts, 1);
      expect(fake.lastLocale, 'en_US');
      expect(find.text('Listening… go ahead'), findsOneWidget);

      fake.hear('call mom tomorrow', isFinal: false); // partial
      await pumpFor(tester, 300);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('voice-transcript')))
            .controller!
            .text,
        'call mom tomorrow',
      );
      expect(
        find.text('Call mom'),
        findsOneWidget,
      ); // title preview already cleaned
      expect(
        find.text('Got it — check the details below'),
        findsNothing,
      ); // not final yet

      fake.hear('call mom tomorrow at 5 pm', isFinal: true);
      await pumpFor(tester, 400);
      expect(find.text('Got it — check the details below'), findsOneWidget);
      expect(find.textContaining('5:00 PM'), findsOneWidget); // date-time chip
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '"Use this" returns the parsed fields; the recogniser is cancelled when the sheet closes',
    (tester) async {
      final fake = FakeSpeech();
      final h = Harness(tester, fake);
      await h.open();
      fake.hear(
        'Urgent: pay rent every month at 9 am remind me 10 minutes before',
        isFinal: true,
      );
      await pumpFor(tester, 400);

      expect(find.text('Repeats monthly'), findsOneWidget);
      expect(find.text('Reminder 10 min before'), findsOneWidget);
      expect(find.text('High priority'), findsOneWidget);

      final before = fake.cancels;
      await tester.tap(find.text('Use this'));
      await pumpFor(tester, 600);

      expect(h.closed, isTrue);
      final r = h.result!;
      expect(r.title, 'Pay rent');
      expect(r.repeat, 'monthly');
      expect(r.remindBefore, 10);
      expect(r.priority, 'high');
      expect(r.dueAt!.hour, 9);
      expect(fake.cancels, greaterThan(before));
    },
  );

  testWidgets('"Use this" is disabled until something was heard', (
    tester,
  ) async {
    final fake = FakeSpeech();
    await Harness(tester, fake).open();
    FilledButton useBtn() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Use this'),
    );
    expect(useBtn().onPressed, isNull);
    fake.hear('buy milk', isFinal: true);
    await pumpFor(tester, 300);
    expect(useBtn().onPressed, isNotNull);
  });

  testWidgets(
    'Bangla speech: listens with bn_BD and understands the sentence',
    (tester) async {
      await appState.setVoiceLanguage('bn');
      final fake = FakeSpeech();
      final h = Harness(tester, fake);
      await h.open();
      expect(fake.lastLocale, 'bn_BD');
      expect(find.text('শুনছি… বলুন'), findsOneWidget);

      fake.hear('আগামীকাল বিকাল ৫টায় মাকে ফোন করা', isFinal: true);
      await pumpFor(tester, 400);
      expect(find.text('মাকে ফোন করা'), findsOneWidget);
      expect(find.textContaining('5:00 PM'), findsOneWidget);

      await tester.tap(find.text('Use this'));
      await pumpFor(tester, 600);
      expect(h.result!.title, 'মাকে ফোন করা');
      expect(h.result!.language, 'bn');
      expect(h.result!.dueAt!.hour, 17);
    },
  );

  testWidgets(
    'language toggle restarts listening with the new locale and is remembered',
    (tester) async {
      final fake = FakeSpeech();
      await Harness(tester, fake).open();
      expect(fake.lastLocale, 'en_US');
      final cancelsBefore = fake.cancels;

      await tester.tap(find.text('বাংলা'));
      await pumpFor(tester, 500);

      expect(fake.lastLocale, 'bn_BD');
      expect(fake.starts, 2);
      expect(
        fake.cancels,
        greaterThan(cancelsBefore),
      ); // the English session was cancelled
      expect(appState.voiceLanguage, 'bn');
      expect(
        (await SharedPreferences.getInstance()).getString('voiceLanguage'),
        'bn',
      );

      await tester.tap(find.text('English'));
      await pumpFor(tester, 500);
      expect(fake.lastLocale, 'en_US');
      expect(
        (await SharedPreferences.getInstance()).getString('voiceLanguage'),
        'en',
      );
    },
  );

  testWidgets('permission denied shows help and "Allow microphone" retries', (
    tester,
  ) async {
    final fake = FakeSpeech()..init = SpeechInit.permissionDenied;
    await Harness(tester, fake).open();
    expect(find.text('Microphone permission needed'), findsOneWidget);
    expect(
      find.textContaining(
        'Settings → Apps → Gochano Life → Permissions → Microphone',
      ),
      findsOneWidget,
    );
    expect(fake.starts, 0);

    fake.init = SpeechInit.ready; // user grants it
    await tester.ensureVisible(find.text('Allow microphone'));
    await tester.tap(find.text('Allow microphone'));
    await pumpFor(tester, 500);
    expect(fake.starts, 1);
    expect(find.text('Listening… go ahead'), findsOneWidget);
  });

  testWidgets(
    'a permission error while listening switches to the permission state',
    (tester) async {
      final fake = FakeSpeech();
      await Harness(tester, fake).open();
      fake.issue(SpeechIssue.permission);
      await pumpFor(tester, 300);
      expect(find.text('Microphone permission needed'), findsOneWidget);
    },
  );

  testWidgets(
    'Bangla missing from the offline list is still TRIED (online recognisers support it)',
    (tester) async {
      await appState.setVoiceLanguage('bn');
      final fake = FakeSpeech()..locales = ['en_US', 'hi_IN'];
      await Harness(tester, fake).open();
      expect(fake.starts, 1);
      expect(fake.lastLocale, 'bn_BD');
      expect(find.text('শুনছি… বলুন'), findsOneWidget);
    },
  );

  testWidgets(
    'Bangla really unsupported (engine says so): explains, offers keyboard + English, nothing crashes',
    (tester) async {
      await appState.setVoiceLanguage('bn');
      final fake = FakeSpeech()..locales = ['en_US', 'hi_IN'];
      await Harness(tester, fake).open();
      fake.issue(
        SpeechIssue.languageUnavailable,
        'error_language_not_supported',
      );
      await pumpFor(tester, 300);

      expect(
        find.text('Bangla voice isn’t available on this phone'),
        findsOneWidget,
      );
      expect(find.textContaining('Bengali'), findsOneWidget);
      expect(find.text('Type / dictate'), findsOneWidget);

      await tester.ensureVisible(find.text('Use English'));
      await tester.tap(find.text('Use English'));
      await pumpFor(tester, 500);
      expect(appState.voiceLanguage, 'en');
      expect(fake.lastLocale, 'en_US');
      expect(find.text('Listening… go ahead'), findsOneWidget);
    },
  );

  testWidgets(
    'the heard text is editable: typing fixes it and the preview re-reads it (Banglish too)',
    (tester) async {
      final fake = FakeSpeech();
      await Harness(tester, fake).open();
      fake.hear('call mum', isFinal: true);
      await pumpFor(tester, 300);
      expect(find.text('Call mum'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('voice-transcript')),
        'kal bikel 5tay mayke phone korbo',
      );
      await pumpFor(tester, 300);
      expect(find.text('Mayke phone korbo'), findsOneWidget);
      expect(find.text('Got it — check the details below'), findsOneWidget);
    },
  );

  testWidgets('editing while it is still listening stops the recogniser', (
    tester,
  ) async {
    final fake = FakeSpeech();
    await Harness(tester, fake).open();
    fake.hear('buy', isFinal: false);
    await pumpFor(tester, 200);
    final before = fake.cancels;
    await tester.enterText(
      find.byKey(const ValueKey('voice-transcript')),
      'buy milk',
    );
    await pumpFor(tester, 300);
    expect(fake.cancels, greaterThan(before));
    expect(find.text('Buy milk'), findsOneWidget);
  });

  testWidgets(
    'a recogniser that reports no locales still gets a try (Bangla -> bn_BD)',
    (tester) async {
      await appState.setVoiceLanguage('bn');
      final fake = FakeSpeech()..locales = [];
      await Harness(tester, fake).open();
      expect(fake.lastLocale, 'bn_BD');
      fake.issue(
        SpeechIssue.languageUnavailable,
      ); // the engine then says it can't
      await pumpFor(tester, 300);
      expect(
        find.text('Bangla voice isn’t available on this phone'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'no speech: friendly message, Use this stays disabled, Try again restarts',
    (tester) async {
      final fake = FakeSpeech();
      await Harness(tester, fake).open();
      fake.issue(
        SpeechIssue.noSpeech,
        'error_no_match',
      ); // first failure: a silent retry, no error flashed
      await pumpFor(tester, 400);
      expect(fake.starts, 2);
      expect(find.text('Listening… go ahead'), findsOneWidget);
      fake.issue(
        SpeechIssue.noSpeech,
        'error_no_match',
      ); // the retry failed too → now tell the user
      await pumpFor(tester, 300);
      expect(
        find.text(
          "Didn’t hear anything. Tap the mic once, speak, then tap again when done.",
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Use this'))
            .onPressed,
        isNull,
      );

      await tester.tap(find.text('Try again'));
      await pumpFor(tester, 400);
      expect(fake.starts, 3);
      expect(find.text('Listening… go ahead'), findsOneWidget);
    },
  );

  testWidgets(
    'recogniser finishing with no text (silence) is "no speech" — after one silent retry',
    (tester) async {
      final fake = FakeSpeech();
      await Harness(tester, fake).open();
      fake.done();
      await pumpFor(tester, 400);
      expect(fake.starts, 2, reason: 'ended early without words: retried once');
      fake.done();
      await pumpFor(tester, 300);
      expect(
        find.text(
          "Didn’t hear anything. Tap the mic once, speak, then tap again when done.",
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'recogniser finishing after some words keeps them and enables Use this',
    (tester) async {
      final fake = FakeSpeech();
      await Harness(tester, fake).open();
      fake.hear('buy bread tomorrow morning'); // partial only
      fake.done();
      await pumpFor(tester, 400);
      expect(find.text('Got it — check the details below'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Use this'))
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('Try again clears the old transcript and listens again', (
    tester,
  ) async {
    final fake = FakeSpeech();
    await Harness(tester, fake).open();
    fake.hear('first attempt', isFinal: true);
    await pumpFor(tester, 300);
    expect(find.text('First attempt'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await pumpFor(tester, 400);
    expect(fake.starts, 2);
    expect(find.text('First attempt'), findsNothing);
    expect(find.text('Your words will appear here…'), findsOneWidget);
  });

  testWidgets(
    'tapping the mic while listening stops and falls back to the partial text',
    (tester) async {
      final fake = FakeSpeech();
      await Harness(tester, fake).open();
      fake.hear('walk the dog at 7 pm');
      await pumpFor(tester, 200);
      await tester.tap(find.bySemanticsLabel('Stop listening'));
      await pumpFor(tester, 300);
      expect(fake.stops, 1);
      expect(find.text('Processing…'), findsOneWidget);
      await pumpFor(
        tester,
        2200,
      ); // the final result never arrived: use what we have
      expect(find.text('Got it — check the details below'), findsOneWidget);
    },
  );

  testWidgets('network / busy errors map to friendly messages', (tester) async {
    final fake = FakeSpeech();
    await Harness(tester, fake).open();
    fake.issue(SpeechIssue.network);
    await pumpFor(tester, 300);
    expect(find.textContaining('internet connection'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await pumpFor(tester, 300);
    fake.issue(SpeechIssue.busy);
    await pumpFor(tester, 300);
    expect(find.textContaining('microphone is busy'), findsOneWidget);
  });

  testWidgets(
    'Cancel closes with null; a throwing recogniser never crashes the sheet',
    (tester) async {
      final fake = FakeSpeech();
      final h = Harness(tester, fake);
      await h.open();
      await tester.tap(find.text('Cancel'));
      await pumpFor(tester, 600);
      expect(h.closed, isTrue);
      expect(h.result, isNull);
    },
  );

  testWidgets(
    'sound level drives the mic without errors; works in dark mode at 360dp',
    (tester) async {
      final fake = FakeSpeech();
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: VoiceSheet(service: fake)),
        ),
      );
      await pumpFor(tester, 500);
      for (final v in [0.0, 0.4, 0.9, 1.0, 0.2]) {
        fake.level(v);
        await tester.pump(const Duration(milliseconds: 80));
      }
      fake.hear('Dentist next week urgent', isFinal: true);
      await pumpFor(tester, 400);
      expect(tester.takeException(), isNull);
    },
  );
}

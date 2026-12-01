import 'package:app/services/speech_service.dart';
import 'package:app/utils/voice_policy.dart';
import 'package:flutter_test/flutter_test.dart';

List<LevelSample> samples(List<double> raws, {int everyMs = 500}) => [
  for (var i = 0; i < raws.length; i++)
    LevelSample(Duration(milliseconds: (i + 1) * everyMs), raws[i]),
];

void main() {
  group('SpeechPausePolicy', () {
    test('is generous until the first words, then short', () {
      expect(SpeechPausePolicy.initialPause, const Duration(seconds: 8));
      expect(
        SpeechPausePolicy.afterWordsPause,
        const Duration(milliseconds: 2500),
      );
      expect(SpeechPausePolicy.listenFor, const Duration(seconds: 45));
      expect(
        SpeechPausePolicy.initialPause,
        greaterThan(const Duration(seconds: 3)),
        reason: 'the old 3 s ended sessions before anyone spoke',
      );
    });

    test('shortens the pause exactly once, on the first non-empty words', () {
      expect(
        SpeechPausePolicy.pauseAfterResult(alreadyShortened: false, words: ''),
        isNull,
      );
      expect(
        SpeechPausePolicy.pauseAfterResult(
          alreadyShortened: false,
          words: '   ',
        ),
        isNull,
      );
      expect(
        SpeechPausePolicy.pauseAfterResult(
          alreadyShortened: false,
          words: 'call',
        ),
        SpeechPausePolicy.afterWordsPause,
      );
      expect(
        SpeechPausePolicy.pauseAfterResult(
          alreadyShortened: true,
          words: 'call mom',
        ),
        isNull,
      );
    });
  });

  group('shouldAutoRetry', () {
    bool retry({
      RetryableIssue? issue = RetryableIssue.noSpeech,
      bool heard = false,
      int ms = 2000,
      int used = 0,
    }) => shouldAutoRetry(
      issue: issue,
      heardWords: heard,
      elapsed: Duration(milliseconds: ms),
      retriesUsed: used,
    );

    test('retries a quick no-match / client error once', () {
      expect(retry(), isTrue);
      expect(retry(issue: RetryableIssue.client), isTrue);
      expect(retry(ms: 6000), isTrue, reason: 'the boundary is inclusive');
    });

    test('never retries when words were heard, after the window, twice, or for other issues', () {
      expect(retry(heard: true), isFalse);
      expect(retry(ms: 6001), isFalse);
      expect(retry(used: 1), isFalse);
      expect(retry(issue: null), isFalse);
    });

    test('retryableFrom: only no-speech and client errors qualify', () {
      expect(retryableFrom(SpeechIssue.noSpeech), RetryableIssue.noSpeech);
      expect(retryableFrom(SpeechIssue.client), RetryableIssue.client);
      for (final i in [
        SpeechIssue.permission,
        SpeechIssue.network,
        SpeechIssue.busy,
        SpeechIssue.audio,
        SpeechIssue.languageUnavailable,
        SpeechIssue.other,
      ]) {
        expect(retryableFrom(i), isNull, reason: '$i');
      }
    });
  });

  group('noSoundDetected', () {
    test('a flat level for a whole session means no sound is arriving', () {
      expect(
        noSoundDetected(
          samples(List.filled(10, -2.0)),
          elapsed: const Duration(seconds: 5),
        ),
        isTrue,
      );
      expect(
        noSoundDetected(
          samples([-2.0, -1.9, -2.1, -2.0, -2.0, -1.95, -2.0, -2.05]),
          elapsed: const Duration(seconds: 3),
        ),
        isTrue,
        reason: 'range 0.2: a dead virtual mic is (almost) perfectly flat',
      );
    });

    test('a moving level means the microphone works', () {
      expect(
        noSoundDetected(
          samples([-2, -1, 3, 8, 2, -2, 5, 9, 1, -1]),
          elapsed: const Duration(seconds: 5),
        ),
        isFalse,
      );
      expect(
        noSoundDetected(
          samples([-2.0, -2.0, -0.4, -2.0, -2.0, -2.0, -2.0, -2.0]),
          elapsed: const Duration(seconds: 4),
        ),
        isFalse,
        reason: 'range 1.6: the level did move',
      );
    });

    test('the threshold is a 0.25 range (a live microphone always wobbles more than that)', () {
      final just = samples([
        0,
        0.2,
        0,
        0.2,
        0,
        0.2,
        0,
        0.2,
        0,
        0.2,
      ]); // range 0.2
      final over = samples([
        0,
        0.3,
        0,
        0.3,
        0,
        0.3,
        0,
        0.3,
        0,
        0.3,
      ]); // range 0.3
      expect(
        noSoundDetected(just, elapsed: const Duration(seconds: 5)),
        isTrue,
      );
      expect(
        noSoundDetected(over, elapsed: const Duration(seconds: 5)),
        isFalse,
      );
    });

    test('too early, too few readings, or too short a stretch: cannot say', () {
      final flat = samples(List.filled(10, 0.0));
      expect(
        noSoundDetected(flat, elapsed: const Duration(milliseconds: 1500)),
        isFalse,
        reason: 'under 2 s',
      );
      expect(
        noSoundDetected(const [], elapsed: const Duration(seconds: 6)),
        isFalse,
        reason: 'no readings at all',
      );
      expect(
        noSoundDetected(samples([0, 0]), elapsed: const Duration(seconds: 6)),
        isFalse,
        reason: 'two readings',
      );
      // readings only from the last second of a 5 s session
      final late = [
        for (var i = 0; i < 3; i++)
          LevelSample(Duration(milliseconds: 4000 + i * 100), 0),
      ];
      expect(
        noSoundDetected(late, elapsed: const Duration(seconds: 5)),
        isFalse,
      );
    });
  });

  group('speechIssueFromError covers the Android codes', () {
    test('mapping table', () {
      const table = {
        'error_no_match': SpeechIssue.noSpeech,
        'error_speech_timeout': SpeechIssue.noSpeech,
        'error_client': SpeechIssue.client,
        'error_audio': SpeechIssue.audio,
        'error_recognizer_busy': SpeechIssue.busy,
        'error_insufficient_permissions': SpeechIssue.permission,
        'error_network': SpeechIssue.network,
        'error_network_timeout': SpeechIssue.network,
        'error_server': SpeechIssue.network,
        'error_language_not_supported': SpeechIssue.languageUnavailable,
        'error_language_unavailable': SpeechIssue.languageUnavailable,
        'error_unknown': SpeechIssue.other,
      };
      table.forEach(
        (raw, issue) => expect(speechIssueFromError(raw), issue, reason: raw),
      );
    });
  });
}

import 'package:app/screens/voice_sheet.dart';
import 'package:app/services/speech_service.dart';
import 'package:app/utils/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pickSpeechLocale', () {
    test('Bangla prefers bn_BD, then bn_IN, then any bn*', () {
      expect(pickSpeechLocale('bn', ['en_US', 'bn_IN', 'bn_BD']), 'bn_BD');
      expect(pickSpeechLocale('bn', ['en_US', 'bn_IN']), 'bn_IN');
      expect(pickSpeechLocale('bn', ['en_US', 'bn_XX']), 'bn_XX');
      expect(pickSpeechLocale('bn', ['bn']), 'bn');
    });

    test('English prefers en_US, then en_GB / en_IN, then any en*', () {
      expect(pickSpeechLocale('en', ['en_GB', 'en_US', 'bn_BD']), 'en_US');
      expect(pickSpeechLocale('en', ['bn_BD', 'en_IN', 'en_GB']), 'en_GB');
      expect(pickSpeechLocale('en', ['bn_BD', 'en_IN']), 'en_IN');
      expect(pickSpeechLocale('en', ['en_AU', 'bn_BD']), 'en_AU');
    });

    test(
      'accepts - or _ separators and any case, and returns the original id',
      () {
        expect(pickSpeechLocale('bn', ['EN-us', 'bn-BD']), 'bn-BD');
        expect(pickSpeechLocale('en', ['en-us']), 'en-us');
      },
    );

    test('returns null when the language is not offered (Bangla missing)', () {
      expect(pickSpeechLocale('bn', ['en_US', 'hi_IN']), isNull);
      expect(pickSpeechLocale('bn', const []), isNull);
      expect(pickSpeechLocale('en', ['bn_BD']), isNull);
    });

    test(
      'does not confuse similar prefixes (e.g. "bng" / "ben" are not "bn")',
      () {
        expect(pickSpeechLocale('bn', ['bng_XX', 'ben_BD']), isNull);
      },
    );
  });

  group('speechIssueFromError', () {
    test('maps the plugin error strings', () {
      expect(speechIssueFromError('error_no_match'), SpeechIssue.noSpeech);
      expect(
        speechIssueFromError('error_speech_timeout'),
        SpeechIssue.noSpeech,
      );
      expect(speechIssueFromError('error_permission'), SpeechIssue.permission);
      expect(
        speechIssueFromError('error_language_not_supported'),
        SpeechIssue.languageUnavailable,
      );
      expect(
        speechIssueFromError('error_language_unavailable'),
        SpeechIssue.languageUnavailable,
      );
      expect(speechIssueFromError('error_network'), SpeechIssue.network);
      expect(
        speechIssueFromError('error_network_timeout'),
        SpeechIssue.network,
      );
      expect(speechIssueFromError('error_server'), SpeechIssue.network);
      expect(speechIssueFromError('error_busy'), SpeechIssue.busy);
      expect(speechIssueFromError('error_recognizer_busy'), SpeechIssue.busy);
      expect(
        speechIssueFromError('error_insufficient_permissions'),
        SpeechIssue.permission,
      );
      expect(
        speechIssueFromError('error_server_disconnected'),
        SpeechIssue.network,
      );
      expect(speechIssueFromError('error_audio'), SpeechIssue.audio);
      expect(speechIssueFromError('error_audio_error'), SpeechIssue.audio);
      expect(speechIssueFromError('error_client'), SpeechIssue.client);
      expect(speechIssueFromError('error_unknown (13)'), SpeechIssue.other);
    });
  });

  group('SoundLevelNormalizer', () {
    test('stays within 0..1 and adapts to the platform range', () {
      final n = SoundLevelNormalizer();
      for (final v in [-50.0, -30.0, -2.0, 10.0, 30.0, -80.0]) {
        final r = n(v);
        expect(r, inInclusiveRange(0.0, 1.0));
      }
      expect(n(30), closeTo(1, 0.0001)); // the loudest value seen so far
    });
  });

  group('voicePreviewChips', () {
    test('only lists what was heard', () {
      final plain = voicePreviewChips(
        parseVoiceTask('Buy milk', now: DateTime(2026, 12, 1, 10, 30)),
      );
      expect(plain, isEmpty);

      final full = voicePreviewChips(
        parseVoiceTask(
          'Urgent: call mom every day at 9 pm remind me 30 minutes before',
          now: DateTime(2026, 12, 1, 10, 30),
        ),
      );
      expect(full.map((c) => c.label), [
        'Tue, Dec 1 · 9:00 PM',
        'Repeats daily',
        'Reminder 30 min before',
        'High priority',
      ]);
      expect(full.last.warn, isTrue);
    });

    test('hour and day reminder labels', () {
      expect(
        voicePreviewChips(
          parseVoiceTask('x 1 hour before', now: DateTime(2026, 12, 1)),
        ).single.label,
        'Reminder 1 hour before',
      );
      expect(
        voicePreviewChips(
          parseVoiceTask('x 2 hours before', now: DateTime(2026, 12, 1)),
        ).single.label,
        'Reminder 2 hours before',
      );
    });
  });
}

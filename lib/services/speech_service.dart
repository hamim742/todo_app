import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import '../utils/voice_policy.dart';

/// Result of preparing the recogniser.
enum SpeechInit { ready, permissionDenied, unavailable }

/// Why listening did not produce text — mapped to friendly messages by the voice sheet.
enum SpeechIssue {
  noSpeech,
  permission,
  languageUnavailable,
  network,
  busy,
  audio,
  client,
  other,
}

/// Maps the plugin's error strings (Android `error_*`, iOS messages) to a [SpeechIssue].
///
/// Android codes: error_no_match, error_speech_timeout (nothing recognised), error_client, error_audio,
/// error_recognizer_busy, error_insufficient_permissions, error_network, error_network_timeout, error_server,
/// error_server_disconnected, error_language_not_supported, error_language_unavailable.
SpeechIssue speechIssueFromError(String msg) {
  final m = msg.toLowerCase();
  if (m.contains('insufficient_permissions') ||
      m.contains('permission') ||
      m.contains('not authorized') ||
      m.contains('denied')) {
    return SpeechIssue.permission;
  }
  if (m.contains('language_not_supported') ||
      m.contains('language_unavailable') ||
      m.contains('language')) {
    return SpeechIssue.languageUnavailable;
  }
  if (m.contains('no_match') ||
      m.contains('speech_timeout') ||
      m.contains('no speech') ||
      m.contains('nomatch')) {
    return SpeechIssue.noSpeech;
  }
  if (m.contains('recognizer_busy') || m.contains('busy')) {
    return SpeechIssue.busy;
  }
  if (m.contains('network') ||
      m.contains('server') ||
      m.contains('too_many_requests') ||
      m.contains('offline')) {
    return SpeechIssue.network;
  }
  if (m.contains('error_audio') || m.contains('audio')) {
    return SpeechIssue.audio;
  }
  if (m.contains('error_client') || m.contains('client')) {
    return SpeechIssue.client;
  }
  return SpeechIssue.other;
}

/// The issues worth one silent retry (see [shouldAutoRetry]); null for everything else.
RetryableIssue? retryableFrom(SpeechIssue issue) => switch (issue) {
  SpeechIssue.noSpeech => RetryableIssue.noSpeech,
  SpeechIssue.client => RetryableIssue.client,
  _ => null,
};

/// Picks the best recogniser locale for a spoken language (`'bn'` or `'en'`) from what the device offers.
/// Bangla: bn_BD, then bn_IN, then any bn*. English: en_US, then en_GB / en_IN, then any en*.
/// Ids may use `_` or `-` and any case; the original id string is returned. Null when nothing fits.
String? pickSpeechLocale(String language, Iterable<String> available) {
  String norm(String id) => id.replaceAll('-', '_').toLowerCase();
  final preferred = language == 'bn'
      ? const ['bn_bd', 'bn_in']
      : const ['en_us', 'en_gb', 'en_in'];
  final list = available.toList();
  for (final p in preferred) {
    for (final id in list) {
      if (norm(id) == p) return id;
    }
  }
  for (final id in list) {
    final n = norm(id);
    if (n == language || n.startsWith('${language}_')) return id;
  }
  return null;
}

/// 'bn' when the phone's language is Bangla, otherwise 'en'.
String defaultVoiceLanguage() =>
    PlatformDispatcher.instance.locale.languageCode.toLowerCase() == 'bn'
    ? 'bn'
    : 'en';

/// Normalises a recogniser sound level (dB; the range differs per platform) to 0..1.
class SoundLevelNormalizer {
  double _lo = -2, _hi = 10;
  double call(double v) {
    if (v < _lo) _lo = v;
    if (v > _hi) _hi = v;
    final span = (_hi - _lo) < 8 ? 8 : (_hi - _lo);
    return ((v - _lo) / span).clamp(0.0, 1.0);
  }
}

/// Defaults re-exported so call sites don't need the policy import.
class SpeechPolicyDefaults {
  const SpeechPolicyDefaults._();
  static const listenFor = SpeechPausePolicy.listenFor;
}

/// The small surface the voice sheet needs — implemented by [PlatformSpeechService] and by fakes in tests.
abstract class SpeechService {
  /// Asks for the microphone / speech permission (first time) and prepares the recogniser.
  Future<SpeechInit> initialize();

  /// Locale ids the device can recognise (e.g. `en_US`, `bn_BD`).
  Future<List<String>> localeIds();

  /// Starts a listening session. [onResult] fires with partial text and then once with `isFinal: true`.
  /// [onDone] fires when the recogniser stopped (silence, timeout, [stop]); [onIssue] on a recogniser error, with the
  /// raw engine message (e.g. `error_no_match`) for diagnostics. [onSoundLevel] gets the level normalised to 0..1 (for
  /// the animation) and the raw engine value (for [noSoundDetected]).
  ///
  /// [pauseFor] is the silence tolerated before the first words; once words arrive the service shortens it to
  /// [pauseAfterWords] (see [SpeechPausePolicy]).
  Future<void> startListening({
    required String localeId,
    required void Function(String text, bool isFinal) onResult,
    void Function(double level, double raw)? onSoundLevel,
    void Function(SpeechIssue issue, String raw)? onIssue,
    void Function()? onDone,
    Duration pauseFor = SpeechPausePolicy.initialPause,
    Duration pauseAfterWords = SpeechPausePolicy.afterWordsPause,
    Duration listenFor = SpeechPolicyDefaults.listenFor,
  });

  /// Stops listening but still delivers the final result.
  Future<void> stop();

  /// Stops listening and discards the result.
  Future<void> cancel();
}

/// Creates the service used by the voice sheet; tests replace it with a fake.
SpeechService Function() speechServiceFactory = () => PlatformSpeechService();

class PlatformSpeechService implements SpeechService {
  final stt.SpeechToText _stt = stt.SpeechToText();
  void Function(SpeechIssue, String)? _onIssue;
  void Function()? _onDone;
  bool _ready = false;
  bool _doneSent = false;

  /// The plugin reports `listening` once the engine is really running. A `done` that arrives before that belongs to
  /// the session we just cancelled (Android is slow to flush it) and must not end the new one.
  bool _sawListening = false;
  bool _shortened = false;
  DateTime _startedAt = DateTime.now();

  @override
  Future<SpeechInit> initialize() async {
    if (kIsWeb) return SpeechInit.unavailable;
    try {
      final ok = await _stt.initialize(
        onError: (e) =>
            _onIssue?.call(speechIssueFromError(e.errorMsg), e.errorMsg),
        onStatus: (s) {
          if (s == stt.SpeechToText.listeningStatus) _sawListening = true;
          final ended =
              s == stt.SpeechToText.doneStatus ||
              s == stt.SpeechToText.notListeningStatus;
          final fresh =
              _sawListening ||
              DateTime.now().difference(_startedAt) >
                  const Duration(milliseconds: 1500);
          if (ended && fresh && !_doneSent) {
            _doneSent = true;
            _onDone?.call();
          }
        },
      );
      if (ok) {
        _ready = true;
        return SpeechInit.ready;
      }
      return (await _stt.hasPermission)
          ? SpeechInit.unavailable
          : SpeechInit.permissionDenied;
    } catch (_) {
      return SpeechInit.unavailable;
    }
  }

  @override
  Future<List<String>> localeIds() async {
    if (!_ready) return const [];
    try {
      return (await _stt.locales()).map((l) => l.localeId).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> startListening({
    required String localeId,
    required void Function(String text, bool isFinal) onResult,
    void Function(double level, double raw)? onSoundLevel,
    void Function(SpeechIssue issue, String raw)? onIssue,
    void Function()? onDone,
    Duration pauseFor = SpeechPausePolicy.initialPause,
    Duration pauseAfterWords = SpeechPausePolicy.afterWordsPause,
    Duration listenFor = SpeechPolicyDefaults.listenFor,
  }) async {
    _onIssue = onIssue;
    _onDone = onDone;
    _doneSent = false;
    _sawListening = false;
    _shortened = false;
    _startedAt = DateTime.now();
    final norm = SoundLevelNormalizer();
    await _stt.listen(
      onResult: (r) {
        // generous silence until the first words, then a short one (see SpeechPausePolicy)
        final shorter = SpeechPausePolicy.pauseAfterResult(
          alreadyShortened: _shortened,
          words: r.recognizedWords,
        );
        if (shorter != null) {
          _shortened = true;
          try {
            _stt.changePauseFor(pauseAfterWords);
          } catch (_) {}
        }
        onResult(r.recognizedWords, r.finalResult);
      },
      onSoundLevelChange: onSoundLevel == null
          ? null
          : (v) => onSoundLevel(norm(v), v),
      listenOptions: stt.SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        listenMode: stt.ListenMode.dictation,
        listenFor: listenFor,
        pauseFor: pauseFor,
        localeId: localeId,
      ),
    );
  }

  @override
  Future<void> stop() async {
    try {
      await _stt.stop();
    } catch (_) {}
  }

  @override
  Future<void> cancel() async {
    _onIssue = null;
    _onDone = null;
    try {
      await _stt.cancel();
    } catch (_) {}
  }
}

/// Opens this app's page in the system settings (only iOS has a URL for it). Returns false when it can't — the
/// caller then tells the user the manual path (Settings → Apps → Gochano Life → Permissions → Microphone).
@visibleForTesting
Future<bool> Function(Uri) voiceUrlLauncher = (u) =>
    launchUrl(u, mode: LaunchMode.externalApplication);

Future<bool> openAppSettingsPage() async {
  if (kIsWeb || !Platform.isIOS) return false;
  try {
    return await voiceUrlLauncher(Uri.parse('app-settings:'));
  } catch (_) {
    return false;
  }
}

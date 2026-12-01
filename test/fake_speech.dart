import 'package:app/services/speech_service.dart';
import 'package:app/utils/voice_policy.dart';

/// A scriptable [SpeechService] for UI tests: the test decides what the "recogniser" hears.
class FakeSpeech implements SpeechService {
  SpeechInit init = SpeechInit.ready;
  List<String> locales = ['en_US', 'bn_BD'];

  String? lastLocale;
  int initCalls = 0, starts = 0, stops = 0, cancels = 0;

  void Function(String text, bool isFinal)? _onResult;
  void Function(double level, double raw)? _onLevel;
  void Function(SpeechIssue issue, String raw)? _onIssue;
  Duration? lastPauseFor, lastPauseAfterWords, lastListenFor;
  void Function()? _onDone;

  @override
  Future<SpeechInit> initialize() async {
    initCalls++;
    return init;
  }

  @override
  Future<List<String>> localeIds() async => locales;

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
    lastPauseFor = pauseFor;
    lastPauseAfterWords = pauseAfterWords;
    lastListenFor = listenFor;
    starts++;
    lastLocale = localeId;
    _onResult = onResult;
    _onLevel = onSoundLevel;
    _onIssue = onIssue;
    _onDone = onDone;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> cancel() async => cancels++;

  // ---- what the test makes the recogniser do
  void hear(String text, {bool isFinal = false}) =>
      _onResult?.call(text, isFinal);
  void level(double v, {double? raw}) => _onLevel?.call(v, raw ?? v);
  void issue(SpeechIssue i, [String raw = '']) => _onIssue?.call(i, raw);
  void done() => _onDone?.call();
}

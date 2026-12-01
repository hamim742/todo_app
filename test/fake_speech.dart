import 'package:app/services/speech_service.dart';

/// A scriptable [SpeechService] for UI tests: the test decides what the "recogniser" hears.
class FakeSpeech implements SpeechService {
  SpeechInit init = SpeechInit.ready;
  List<String> locales = ['en_US', 'bn_BD'];

  String? lastLocale;
  int initCalls = 0, starts = 0, stops = 0, cancels = 0;

  void Function(String text, bool isFinal)? _onResult;
  void Function(double level)? _onLevel;
  void Function(SpeechIssue issue)? _onIssue;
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
    void Function(double level)? onSoundLevel,
    void Function(SpeechIssue issue)? onIssue,
    void Function()? onDone,
    Duration pauseFor = const Duration(seconds: 3),
    Duration listenFor = const Duration(seconds: 30),
  }) async {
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
  void hear(String text, {bool isFinal = false}) => _onResult?.call(text, isFinal);
  void level(double v) => _onLevel?.call(v);
  void issue(SpeechIssue i) => _onIssue?.call(i);
  void done() => _onDone?.call();
}

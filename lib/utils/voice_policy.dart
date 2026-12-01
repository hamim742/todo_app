// Pure rules for the voice sheet — no plugins, so they are unit-testable.

/// One microphone level reading: time since listening started and the raw engine value (dB on iOS, RMS on Android).
class LevelSample {
  const LevelSample(this.at, this.raw);
  final Duration at;
  final double raw;
}

/// How long the recogniser may stay silent.
///
/// `speech_to_text` (7.4+) stops an Android session when no WORDS were recognised for `pauseFor`, counted from the
/// moment listening starts. Android's recogniser needs ~1 s to warm up and people take a moment to begin, so a short
/// first pause (we used 3 s) ended most sessions before the user said anything. So: a generous pause until the first
/// words arrive, then a short one so it still finishes promptly after you stop talking.
class SpeechPausePolicy {
  const SpeechPausePolicy._();

  /// Silence tolerated before the first recognised words.
  static const initialPause = Duration(seconds: 8);

  /// Silence tolerated once the user is talking.
  static const afterWordsPause = Duration(milliseconds: 2500);

  /// Hard cap for one session.
  static const listenFor = Duration(seconds: 45);

  /// The pause to apply now: `null` means "keep the current one". Returns [afterWordsPause] exactly once, as soon as
  /// the first non-empty words arrive.
  static Duration? pauseAfterResult({
    required bool alreadyShortened,
    required String words,
  }) => !alreadyShortened && words.trim().isNotEmpty ? afterWordsPause : null;
}

/// Engine failures that are often just a first-attempt hiccup on Android (`error_no_match`, `error_client`,
/// `error_speech_timeout`) — worth ONE silent retry before bothering the user.
enum RetryableIssue { noSpeech, client }

/// Should the sheet silently restart listening?
/// Only when nothing was heard yet, the session died early, and no retry was used already.
bool shouldAutoRetry({
  required RetryableIssue? issue,
  required bool heardWords,
  required Duration elapsed,
  required int retriesUsed,
  Duration window = const Duration(seconds: 6),
  int maxRetries = 1,
}) =>
    issue != null &&
    !heardWords &&
    retriesUsed < maxRetries &&
    elapsed <= window;

/// "No sound is reaching the microphone": over a whole session (at least [minDuration]) the raw level never moved
/// more than [minRange] — typical of an emulator whose virtual microphone is off, or a muted/blocked mic.
/// A working microphone always wobbles a little with room noise, while a dead virtual one is perfectly flat, so the
/// range is tiny and the time short.
/// Needs a couple of samples; with none we cannot say.
bool noSoundDetected(
  List<LevelSample> samples, {
  required Duration elapsed,
  Duration minDuration = const Duration(seconds: 2),
  double minRange = 0.25,
}) {
  if (elapsed < minDuration || samples.length < 3) return false;
  final span = samples.last.at - samples.first.at;
  if (span < minDuration - const Duration(milliseconds: 1500)) {
    return false; // too short a stretch of readings
  }
  var lo = samples.first.raw, hi = samples.first.raw;
  for (final s in samples) {
    if (s.raw < lo) lo = s.raw;
    if (s.raw > hi) hi = s.raw;
  }
  return hi - lo < minRange;
}

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../services/speech_service.dart';
import '../theme.dart';
import '../utils/voice_parser.dart';
import '../utils/voice_policy.dart';
import '../l10n/lang.dart';
import '../utils/dates.dart' show dateTimeLabel;

/// Opens the "speak your task" sheet. Resolves to what was understood when the user taps **Use this**
/// (null when cancelled).
///
/// When the microphone can't be used the sheet offers **Type it instead**; [onTypeInstead] then runs once the sheet
/// has closed (e.g. to focus the title field so the user can dictate with the keyboard's own microphone).
Future<ParsedVoice?> showVoiceSheet(
  BuildContext context, {
  VoidCallback? onTypeInstead,
}) async {
  var typeInstead = false;
  final result = await showModalBottomSheet<ParsedVoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => VoiceSheet(onTypeInstead: () => typeInstead = true),
  );
  if (typeInstead && result == null) onTypeInstead?.call();
  return result;
}

/// One preview chip under the transcript ("Tomorrow · 5:00 PM", "Repeats daily", …).
class VoiceChipData {
  const VoiceChipData(this.icon, this.label, {this.warn = false});
  final IconData icon;
  final String label;
  final bool warn;
}

String _remindLabel(int minutes) {
  if (isBn) {
    if (minutes % 1440 == 0) return '${n(minutes ~/ 1440)} দিন আগে';
    if (minutes % 60 == 0) return '${n(minutes ~/ 60)} ঘণ্টা আগে';
    return '${n(minutes)} মিনিট আগে';
  }
  if (minutes % 1440 == 0) return '${minutes ~/ 1440} day before';
  if (minutes % 60 == 0) {
    return minutes == 60 ? '1 hour before' : '${minutes ~/ 60} hours before';
  }
  return '$minutes min before';
}

/// What the sentence contained, as chips (pure — unit-tested).
List<VoiceChipData> voicePreviewChips(ParsedVoice p) => [
  if (p.dueAt != null)
    VoiceChipData(
      Icons.event_rounded,
      isBn
          ? dateTimeLabel(p.dueAt!)
          : DateFormat('EEE, MMM d · h:mm a').format(p.dueAt!),
    ),
  if (p.repeat != null && p.repeat != 'none')
    VoiceChipData(
      Icons.repeat_rounded,
      tr('Repeats ${p.repeat}', switch (p.repeat) {
        'daily' => 'প্রতিদিন',
        'weekly' => 'প্রতি সপ্তাহে',
        'monthly' => 'প্রতি মাসে',
        _ => 'পুনরাবৃত্তি',
      }),
    ),
  if (p.remindBefore != null)
    VoiceChipData(
      Icons.notifications_active_outlined,
      tr(
        'Reminder ${_remindLabel(p.remindBefore!)}',
        'রিমাইন্ডার ${_remindLabel(p.remindBefore!)}',
      ),
    ),
  if (p.priority == 'high')
    VoiceChipData(
      Icons.priority_high_rounded,
      tr('High priority', 'বেশি গুরুত্ব'),
      warn: true,
    ),
];

enum VoiceState {
  starting,
  listening,
  processing,
  heard,
  noSpeech,

  /// The engine ran but the microphone delivered no sound at all (muted / blocked / emulator mic off).
  noSound,
  permissionDenied,
  languageUnavailable,
  unavailable,
  error,
}

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({
    super.key,
    this.service,
    this.onTypeInstead,
    @visibleForTesting this.clock,
  });

  /// Injected in tests; otherwise [speechServiceFactory] builds the real recogniser.
  final SpeechService? service;

  /// Tapped tr("Type it instead", 'লিখে দিন'): the sheet closes itself, this just records the choice.
  final VoidCallback? onTypeInstead;

  /// Time source for the session diagnostics (retry window, no-sound check). Tests drive it by hand.
  final DateTime Function()? clock;

  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet>
    with SingleTickerProviderStateMixin {
  late final SpeechService _service = widget.service ?? speechServiceFactory();
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  final ValueNotifier<double> _level = ValueNotifier(0);
  Timer? _finalFallback;
  Timer? _levelCheck;

  // diagnostics for one listening session
  final List<LevelSample> _samples = [];
  DateTime _now() => (widget.clock ?? DateTime.now)();
  late DateTime _startedAt = _now();
  int _retries = 0;
  bool _retrying = false;
  bool _heardWords = false;

  /// The raw engine error (e.g. `error_no_match`), shown under the friendly message.
  String? _detail;

  late String _lang = appState.voiceLanguage;
  VoiceState _state = VoiceState.starting;
  List<String> _locales = const [];
  String _transcript = '';
  ParsedVoice? _parsed;
  String? _message;
  bool _settingsFailed = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _finalFallback?.cancel();
    _levelCheck?.cancel();
    _service.cancel();
    _breath.dispose();
    _level.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ recogniser lifecycle
  Future<void> _boot() async {
    setState(() {
      _state = VoiceState.starting;
      _message = null;
    });
    final init = await _service.initialize();
    if (!mounted) return;
    if (init == SpeechInit.permissionDenied) {
      return setState(() => _state = VoiceState.permissionDenied);
    }
    if (init == SpeechInit.unavailable) {
      return setState(() => _state = VoiceState.unavailable);
    }
    _locales = await _service.localeIds();
    if (!mounted) return;
    await _start();
  }

  /// [auto] = the silent retry: keep the "listening" look instead of flashing through states.
  Future<void> _start({bool auto = false}) async {
    _finalFallback?.cancel();
    _levelCheck?.cancel();
    await _service.cancel();
    if (!mounted) return;
    // No locale list (some devices report none): try the standard ids and let the recogniser decide.
    final id =
        pickSpeechLocale(_lang, _locales) ??
        (_locales.isEmpty ? (_lang == 'bn' ? 'bn_BD' : 'en_US') : null);
    if (id == null) {
      return setState(
        () => _state = _lang == 'bn'
            ? VoiceState.languageUnavailable
            : VoiceState.unavailable,
      );
    }
    if (!auto) _retries = 0;
    _retrying = false;
    _samples.clear();
    _heardWords = false;
    _startedAt = _now();
    setState(() {
      _state = VoiceState.listening;
      if (!auto) {
        _transcript = '';
        _parsed = null;
        _message = null;
        _detail = null;
      }
    });
    _level.value = 0;
    if (!auto) HapticFeedback.lightImpact();
    if (!MediaQuery.disableAnimationsOf(context)) _breath.repeat(reverse: true);
    _levelCheck = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _checkSound(),
    );
    try {
      await _service.startListening(
        localeId: id,
        onResult: _onResult,
        onSoundLevel: (v, raw) {
          if (!mounted) return;
          _level.value = v;
          _samples.add(LevelSample(_now().difference(_startedAt), raw));
        },
        onIssue: _onIssue,
        onDone: _onDone,
      );
    } catch (_) {
      if (mounted) setState(() => _state = VoiceState.error);
    }
  }

  /// Runs twice a second while listening with no words yet: if the level has not moved for several seconds the
  /// microphone is not delivering sound, so say so instead of waiting for a pointless "didn't catch that".
  void _checkSound() {
    if (!mounted ||
        _state != VoiceState.listening ||
        _heardWords ||
        _transcript.isNotEmpty) {
      _levelCheck?.cancel();
      return;
    }
    if (noSoundDetected(_samples, elapsed: _now().difference(_startedAt))) {
      _levelCheck?.cancel();
      _service.cancel();
      setState(() => _state = VoiceState.noSound);
      _stopped();
    }
  }

  /// First-attempt hiccup on Android: start again quietly once before showing an error.
  Future<void> _retrySilently() async {
    _retrying = true;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || _state != VoiceState.listening) {
      _retrying = false;
      return;
    }
    await _start(auto: true);
  }

  void _onResult(String text, bool isFinal) {
    if (!mounted) return;
    final t = text.trim();
    if (t.isNotEmpty) {
      _heardWords = true;
      _levelCheck?.cancel();
    }
    if (isFinal && t.isEmpty && !_heardWords) {
      // Android's recogniser ends a silent session with an EMPTY final result: same handling as "done, no words"
      // (silent retry → "no sound reaching the microphone" → "didn't catch that")
      return _endedWithoutWords();
    }
    setState(() {
      _transcript = t;
      _parsed = t.isEmpty ? null : parseVoiceTask(t);
      if (isFinal) _state = t.isEmpty ? VoiceState.noSpeech : VoiceState.heard;
    });
    if (isFinal) _stopped();
  }

  /// The session ended and nothing was recognised.
  void _endedWithoutWords() {
    final elapsed = _now().difference(_startedAt);
    final dead = noSoundDetected(_samples, elapsed: elapsed);
    // a flat level means the mic delivers nothing: retrying would just fail again, so say it straight away
    if (!dead &&
        shouldAutoRetry(
          issue: RetryableIssue.noSpeech,
          heardWords: _heardWords,
          elapsed: elapsed,
          retriesUsed: _retries,
        )) {
      _retries++;
      unawaited(_retrySilently());
      return;
    }
    setState(() {
      _state = dead ? VoiceState.noSound : VoiceState.noSpeech;
      _detail ??= _diagnostics(elapsed);
    });
    _stopped();
  }

  /// A one-line summary that makes a screenshot enough to diagnose: how long it listened and how much the level moved.
  String _diagnostics(Duration elapsed) {
    var range = 0.0;
    if (_samples.isNotEmpty) {
      var lo = _samples.first.raw, hi = _samples.first.raw;
      for (final s in _samples) {
        if (s.raw < lo) lo = s.raw;
        if (s.raw > hi) hi = s.raw;
      }
      range = hi - lo;
    }
    return 'listened ${(elapsed.inMilliseconds / 1000).toStringAsFixed(1)} s · ${_samples.length} level readings · level range ${range.toStringAsFixed(2)}';
  }

  void _onDone() {
    if (!mounted || _retrying) return;
    if (_state != VoiceState.listening && _state != VoiceState.processing) {
      return;
    }
    if (_transcript.isEmpty && _state == VoiceState.listening) {
      // the session ended without words and without an error: treat it like "no match"
      return _endedWithoutWords();
    }
    setState(
      () =>
          _state = _transcript.isEmpty ? VoiceState.noSpeech : VoiceState.heard,
    );
    _stopped();
  }

  void _onIssue(SpeechIssue issue, String raw) {
    if (!mounted || _retrying) return;
    _detail = raw.isEmpty ? _detail : raw;
    final elapsed = _now().difference(_startedAt);
    final heard = _heardWords || _transcript.isNotEmpty;
    if (_state == VoiceState.listening &&
        shouldAutoRetry(
          issue: retryableFrom(issue),
          heardWords: heard,
          elapsed: elapsed,
          retriesUsed: _retries,
        )) {
      _retries++;
      unawaited(_retrySilently());
      return;
    }
    setState(() {
      switch (issue) {
        case SpeechIssue.noSpeech:
        case SpeechIssue.client:
          if (heard) {
            _state = VoiceState.heard;
          } else if (noSoundDetected(_samples, elapsed: elapsed)) {
            _state = VoiceState.noSound;
          } else if (issue == SpeechIssue.client) {
            _state = VoiceState.error;
            _message = tr(
              "The speech service didn't respond. Tap the mic to try again.",
              'ভয়েস সার্ভিস সাড়া দেয়নি। আবার চেষ্টা করতে মাইকে চাপুন।',
            );
          } else {
            _state = VoiceState.noSpeech;
          }
        case SpeechIssue.permission:
          _state = VoiceState.permissionDenied;
        case SpeechIssue.languageUnavailable:
          _state = VoiceState.languageUnavailable;
        case SpeechIssue.network:
          _state = VoiceState.error;
          _message = tr(
            'The speech service needs an internet connection. Check your connection and try again.',
            'ভয়েস সার্ভিসের জন্য ইন্টারনেট লাগবে। সংযোগ দেখে আবার চেষ্টা করুন।',
          );
        case SpeechIssue.busy:
          _state = VoiceState.error;
          _message = tr(
            'The microphone is busy. Close other apps using it and try again.',
            'মাইক্রোফোন অন্য কাজে ব্যস্ত। অন্য অ্যাপ বন্ধ করে আবার চেষ্টা করুন।',
          );
        case SpeechIssue.audio:
          _state = VoiceState.error;
          _message = tr(
            "The microphone couldn't be opened. Close other apps using it and try again.",
            'মাইক্রোফোন চালু করা গেল না। অন্য অ্যাপ বন্ধ করে আবার চেষ্টা করুন।',
          );
        case SpeechIssue.other:
          _state = VoiceState.error;
          _message = null;
      }
    });
    _stopped();
  }

  void _stopped() {
    _finalFallback?.cancel();
    _levelCheck?.cancel();
    _breath
      ..stop()
      ..value = 0;
    _level.value = 0;
    HapticFeedback.selectionClick();
  }

  Future<void> _tapMic() async {
    if (_state == VoiceState.listening) {
      setState(() => _state = VoiceState.processing);
      await _service.stop();
      // the final result normally arrives right away; if it doesn't, use what we have
      _finalFallback = Timer(const Duration(seconds: 2), () {
        if (mounted && _state == VoiceState.processing) {
          setState(
            () => _state = _transcript.isEmpty
                ? VoiceState.noSpeech
                : VoiceState.heard,
          );
          _stopped();
        }
      });
    } else if (_state != VoiceState.processing &&
        _state != VoiceState.starting) {
      await _start();
    }
  }

  Future<void> _setLanguage(String lang) async {
    if (lang == _lang) return;
    HapticFeedback.selectionClick();
    await appState.setVoiceLanguage(lang);
    if (!mounted) return;
    setState(() => _lang = lang);
    if (_state == VoiceState.starting ||
        _state == VoiceState.permissionDenied ||
        _state == VoiceState.unavailable) {
      return;
    }
    await _start();
  }

  Future<void> _openSettings() async {
    final ok = await openAppSettingsPage();
    if (mounted && !ok) setState(() => _settingsFailed = true);
  }

  /// States where speech can't be relied on right now — all of them offer the keyboard as a way out.
  bool get _offersTyping => switch (_state) {
    VoiceState.noSpeech ||
    VoiceState.noSound ||
    VoiceState.permissionDenied ||
    VoiceState.languageUnavailable ||
    VoiceState.unavailable ||
    VoiceState.error => true,
    _ => false,
  };

  bool get _showsDetail => _offersTyping && (_detail?.isNotEmpty ?? false);

  Widget _detailLine(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: SelectableText(
      tr('Details: $_detail', 'বিস্তারিত: $_detail'),
      key: const ValueKey('voice-detail'),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12,
        color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
      ),
    ),
  );

  Widget _typeInstead(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      children: [
        TextButton.icon(
          key: const ValueKey('voice-type-instead'),
          onPressed: () {
            widget.onTypeInstead?.call();
            Navigator.pop(context);
          },
          icon: const Icon(Icons.keyboard_alt_outlined),
          label: Text(tr('Type it instead', 'লিখে দিন')),
        ),
        Text(
          tr(
            'Tip: tap the microphone on your keyboard',
            'টিপ: কিবোর্ডের মাইক্রোফোনে চাপুন',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      ],
    ),
  );

  Widget _noSoundHelp(ColorScheme scheme) => _HelpCard(
    scheme: scheme,
    message: tr(
      'The microphone is on, but nothing is coming through.\n\n'
          '• On an emulator: open Extended controls (…) → Microphone → turn ON “Virtual microphone uses host audio input”, '
          'and allow the emulator to use the microphone in macOS System Settings → Privacy & Security → Microphone.\n'
          '• On a phone: check the microphone isn’t muted or blocked, and that no other app is using it.',
      'মাইক্রোফোন চালু আছে, কিন্তু কোনো শব্দ আসছে না।\n\n'
          '• ফোনে: মাইক্রোফোন মিউট বা ব্লক করা আছে কি না, আর অন্য কোনো অ্যাপ এটা ব্যবহার করছে কি না দেখুন।\n'
          '• এমুলেটরে: Extended controls (…) → Microphone → “Virtual microphone uses host audio input” চালু করুন।',
    ),
  );

  bool get _canUse =>
      _state != VoiceState.starting && (_parsed?.title.isNotEmpty ?? false);

  // ------------------------------------------------------------------ UI
  String get _statusText => switch (_state) {
    VoiceState.starting => tr(
      'Getting the microphone ready…',
      'মাইক্রোফোন প্রস্তুত হচ্ছে…',
    ),
    VoiceState.listening =>
      (isBn || _lang == 'bn') ? 'শুনছি… বলুন' : 'Listening… go ahead',
    VoiceState.processing => tr('Processing…', 'বুঝে নিচ্ছি…'),
    VoiceState.heard => tr(
      'Got it — check the details below',
      'বুঝেছি — নিচের তথ্যগুলো দেখে নিন',
    ),
    VoiceState.noSpeech => tr(
      "Didn't catch that. Tap the mic and try again.",
      'ঠিক বুঝতে পারিনি। মাইকে চেপে আবার বলুন।',
    ),
    VoiceState.noSound => tr(
      'No sound is reaching the microphone.',
      'মাইক্রোফোনে কোনো শব্দ পৌঁছাচ্ছে না।',
    ),
    VoiceState.permissionDenied => tr(
      'Microphone permission needed',
      'মাইক্রোফোনের অনুমতি দরকার',
    ),
    VoiceState.languageUnavailable => tr(
      'Bangla voice isn’t available on this phone',
      'এই ফোনে বাংলা ভয়েস নেই',
    ),
    VoiceState.unavailable => tr(
      'Voice input isn’t available',
      'ভয়েস ইনপুট পাওয়া যাচ্ছে না',
    ),
    VoiceState.error =>
      _message ??
          tr(
            'Something went wrong with voice input. Please try again.',
            'ভয়েস ইনপুটে সমস্যা হয়েছে। আবার চেষ্টা করুন।',
          ),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final example = _lang == 'bn'
        ? 'যেমন: “আগামীকাল বিকাল ৫টায় মাকে ফোন করা”'
        : 'e.g. “Call mom tomorrow at 5 pm”';
    final chips = _parsed == null
        ? const <VoiceChipData>[]
        : voicePreviewChips(_parsed!);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          12 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        // the content scrolls on short phones; the action buttons stay pinned at the bottom
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr('Speak your task', 'বলে কাজ যোগ করুন'),
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Say what and when — I’ll fill in the details. $example',
                        'কী আর কখন বলুন — বাকিটা আমি পূরণ করে দেব। $example',
                      ),
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'bn', label: Text('বাংলা')),
                        ButtonSegment(value: 'en', label: Text('English')),
                      ],
                      selected: {_lang},
                      onSelectionChanged: (s) => _setLanguage(s.first),
                    ),
                    const SizedBox(height: 22),
                    Center(
                      child: _MicButton(
                        state: _state,
                        level: _level,
                        breath: _breath,
                        onTap: _tapMic,
                      ),
                    ),
                    const SizedBox(height: 14),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Text(
                        _statusText,
                        key: ValueKey(_statusText),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: switch (_state) {
                            VoiceState.listening => scheme.primary,
                            VoiceState.noSpeech ||
                            VoiceState.noSound ||
                            VoiceState.error ||
                            VoiceState.permissionDenied ||
                            VoiceState.languageUnavailable ||
                            VoiceState.unavailable => scheme.error,
                            _ => scheme.onSurfaceVariant,
                          },
                        ),
                      ),
                    ),
                    if (_state == VoiceState.permissionDenied)
                      _permissionHelp(scheme),
                    if (_state == VoiceState.languageUnavailable)
                      _languageHelp(scheme),
                    if (_state == VoiceState.unavailable)
                      _HelpCard(
                        scheme: scheme,
                        message: tr(
                          'This phone can’t recognise speech right now. Use the microphone on your keyboard to dictate instead, or type the task.',
                          'এই ফোন এখন কথা চিনতে পারছে না। কিবোর্ডের মাইক্রোফোন দিয়ে বলুন, অথবা কাজটি লিখে দিন।',
                        ),
                      ),
                    if (_state == VoiceState.noSound) _noSoundHelp(scheme),
                    if (_showsDetail) _detailLine(scheme),
                    const SizedBox(height: 14),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      constraints: const BoxConstraints(minHeight: 84),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _state == VoiceState.listening
                              ? scheme.primary.withValues(alpha: 0.6)
                              : scheme.outlineVariant,
                        ),
                      ),
                      child: Text(
                        _transcript.isEmpty
                            ? (_state == VoiceState.listening
                                  ? tr(
                                      'Your words will appear here…',
                                      'আপনার কথা এখানে দেখা যাবে…',
                                    )
                                  : '—')
                            : _transcript,
                        key: const ValueKey('voice-transcript'),
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                          color: _transcript.isEmpty
                              ? scheme.onSurfaceVariant
                              : scheme.onSurface,
                        ),
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _parsed == null || _parsed!.title.isEmpty
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('TASK', 'কাজ'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _parsed!.title,
                                    key: const ValueKey('voice-title'),
                                    style: text.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (chips.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (final c in chips) _PreviewChip(c),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        _state == VoiceState.starting ||
                            _state == VoiceState.processing
                        ? null
                        : _tapMicOrRetry,
                    icon: Icon(
                      _state == VoiceState.listening
                          ? Icons.stop_rounded
                          : Icons.refresh_rounded,
                    ),
                    label: Text(
                      _state == VoiceState.listening
                          ? tr('Stop', 'থামুন')
                          : tr('Try again', 'আবার চেষ্টা করুন'),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _canUse
                        ? () => Navigator.pop(context, _parsed)
                        : null,
                    icon: const Icon(Icons.check_rounded),
                    label: Text(tr('Use this', 'এটাই নিন')),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            // pinned (not scrolled away on a short phone): the way out when speech can't be relied on
            if (_offersTyping) _typeInstead(scheme),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel', 'বাতিল')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _tapMicOrRetry() async {
    if (_state == VoiceState.permissionDenied ||
        _state == VoiceState.unavailable) {
      return _boot();
    }
    return _tapMic();
  }

  Widget _permissionHelp(ColorScheme scheme) => _HelpCard(
    scheme: scheme,
    message: tr(
      'Allow the microphone so Ghonta can hear you. If you chose “Don’t ask again”, turn it on in '
          'Settings → Apps → Ghonta → Permissions → Microphone.',
      'ঘণ্টা যেন আপনার কথা শুনতে পারে, তাই মাইক্রোফোনের অনুমতি দিন। “আর জিজ্ঞেস করবেন না” বেছে থাকলে '
          'Settings → Apps → Ghonta → Permissions → Microphone থেকে চালু করুন।',
    ),
    actions: [
      TextButton(
        onPressed: _boot,
        child: Text(tr('Allow microphone', 'মাইক্রোফোনের অনুমতি দিন')),
      ),
      if (_settingsFailed == false)
        TextButton(
          onPressed: _openSettings,
          child: Text(tr('Open settings', 'সেটিংস খুলুন')),
        ),
    ],
  );

  Widget _languageHelp(ColorScheme scheme) => _HelpCard(
    scheme: scheme,
    message: tr(
      'To speak Bangla, install it in your phone’s voice settings (Settings → Google → Voice typing / Speech services → '
          'Languages → Bengali), or use the microphone on your keyboard. You can also speak English.',
      'বাংলায় বলতে ফোনের ভয়েস সেটিংসে বাংলা ইনস্টল করুন (Settings → Google → Voice typing / Speech services → '
          'Languages → Bengali), অথবা কিবোর্ডের মাইক্রোফোন ব্যবহার করুন। ইংরেজিতেও বলতে পারেন।',
    ),
    actions: [
      TextButton(
        onPressed: () => _setLanguage('en'),
        child: Text(tr('Use English', 'ইংরেজি ব্যবহার করুন')),
      ),
    ],
  );
}

class _HelpCard extends StatelessWidget {
  const _HelpCard({
    required this.scheme,
    required this.message,
    this.actions = const [],
  });
  final ColorScheme scheme;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
    decoration: BoxDecoration(
      color: AppColors.amber.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: TextStyle(color: scheme.onSurface, height: 1.35)),
        if (actions.isNotEmpty) Wrap(spacing: 4, children: actions),
      ],
    ),
  );
}

class _PreviewChip extends StatelessWidget {
  const _PreviewChip(this.data);
  final VoiceChipData data;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = data.warn ? scheme.errorContainer : scheme.secondaryContainer;
    final fg = data.warn
        ? scheme.onErrorContainer
        : scheme.onSecondaryContainer;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.85, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Transform.scale(scale: t, child: child),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(data.icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                data.label,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Big round mic button: breathes while listening, its ring grows with the voice level.
class _MicButton extends StatelessWidget {
  const _MicButton({
    required this.state,
    required this.level,
    required this.breath,
    required this.onTap,
  });
  final VoiceState state;
  final ValueNotifier<double> level;
  final Animation<double> breath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final listening = state == VoiceState.listening;
    final busy = state == VoiceState.starting || state == VoiceState.processing;
    return Semantics(
      button: true,
      label: listening
          ? tr('Stop listening', 'শোনা বন্ধ করুন')
          : tr('Start listening', 'শোনা শুরু করুন'),
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 150,
          height: 150,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: Listenable.merge([breath, level]),
                builder: (context, _) {
                  final scale = listening
                      ? 1 + 0.18 * breath.value + 0.55 * level.value
                      : 1.0;
                  return Transform.scale(
                    scale: scale,
                    child: Container(
                      width: 104,
                      height: 104,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            (listening
                                    ? scheme.primary
                                    : scheme.primaryContainer)
                                .withValues(alpha: listening ? 0.18 : 0.0),
                      ),
                    ),
                  );
                },
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: listening
                      ? const LinearGradient(
                          colors: [AppColors.blue, AppColors.sky],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : null,
                  color: listening ? null : scheme.primaryContainer,
                  boxShadow: [
                    if (listening)
                      BoxShadow(
                        color: AppColors.blue.withValues(alpha: 0.35),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                  ],
                ),
                child: busy
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: scheme.primary,
                        ),
                      )
                    : Icon(
                        listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                        size: 40,
                        color: listening
                            ? Colors.white
                            : scheme.onPrimaryContainer,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

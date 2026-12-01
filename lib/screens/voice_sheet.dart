import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../services/speech_service.dart';
import '../theme.dart';
import '../utils/voice_parser.dart';

/// Opens the "speak your task" sheet. Resolves to what was understood when the user taps **Use this**
/// (null when cancelled).
Future<ParsedVoice?> showVoiceSheet(BuildContext context) {
  return showModalBottomSheet<ParsedVoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const VoiceSheet(),
  );
}

/// One preview chip under the transcript ("Tomorrow · 5:00 PM", "Repeats daily", …).
class VoiceChipData {
  const VoiceChipData(this.icon, this.label, {this.warn = false});
  final IconData icon;
  final String label;
  final bool warn;
}

String _remindLabel(int minutes) {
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
      DateFormat('EEE, MMM d · h:mm a').format(p.dueAt!),
    ),
  if (p.repeat != null && p.repeat != 'none')
    VoiceChipData(Icons.repeat_rounded, 'Repeats ${p.repeat}'),
  if (p.remindBefore != null)
    VoiceChipData(
      Icons.notifications_active_outlined,
      'Reminder ${_remindLabel(p.remindBefore!)}',
    ),
  if (p.priority == 'high')
    const VoiceChipData(
      Icons.priority_high_rounded,
      'High priority',
      warn: true,
    ),
];

enum VoiceState {
  starting,
  listening,
  processing,
  heard,
  noSpeech,
  permissionDenied,
  languageUnavailable,
  unavailable,
  error,
}

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({super.key, this.service});

  /// Injected in tests; otherwise [speechServiceFactory] builds the real recogniser.
  final SpeechService? service;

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

  Future<void> _start() async {
    _finalFallback?.cancel();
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
    setState(() {
      _state = VoiceState.listening;
      _transcript = '';
      _parsed = null;
      _message = null;
    });
    _level.value = 0;
    HapticFeedback.lightImpact();
    if (!MediaQuery.disableAnimationsOf(context)) _breath.repeat(reverse: true);
    try {
      await _service.startListening(
        localeId: id,
        onResult: _onResult,
        onSoundLevel: (v) {
          if (mounted) _level.value = v;
        },
        onIssue: _onIssue,
        onDone: _onDone,
      );
    } catch (_) {
      if (mounted) setState(() => _state = VoiceState.error);
    }
  }

  void _onResult(String text, bool isFinal) {
    if (!mounted) return;
    final t = text.trim();
    setState(() {
      _transcript = t;
      _parsed = t.isEmpty ? null : parseVoiceTask(t);
      if (isFinal) _state = t.isEmpty ? VoiceState.noSpeech : VoiceState.heard;
    });
    if (isFinal) _stopped();
  }

  void _onDone() {
    if (!mounted || _state != VoiceState.listening && _state != VoiceState.processing) {
      return;
    }
    setState(
      () =>
          _state = _transcript.isEmpty ? VoiceState.noSpeech : VoiceState.heard,
    );
    _stopped();
  }

  void _onIssue(SpeechIssue issue) {
    if (!mounted) return;
    setState(() {
      switch (issue) {
        case SpeechIssue.noSpeech:
          _state = _transcript.isEmpty ? VoiceState.noSpeech : VoiceState.heard;
        case SpeechIssue.permission:
          _state = VoiceState.permissionDenied;
        case SpeechIssue.languageUnavailable:
          _state = VoiceState.languageUnavailable;
        case SpeechIssue.network:
          _state = VoiceState.error;
          _message = 'The speech service needs an internet connection. Check your connection and try again.';
        case SpeechIssue.busy:
          _state = VoiceState.error;
          _message = 'The microphone is busy. Close other apps using it and try again.';
        case SpeechIssue.other:
          _state = VoiceState.error;
          _message = null;
      }
    });
    _stopped();
  }

  void _stopped() {
    _finalFallback?.cancel();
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
    if (_state == VoiceState.starting || _state == VoiceState.permissionDenied || _state == VoiceState.unavailable) {
      return;
    }
    await _start();
  }

  Future<void> _openSettings() async {
    final ok = await openAppSettingsPage();
    if (mounted && !ok) setState(() => _settingsFailed = true);
  }

  bool get _canUse =>
      _state != VoiceState.starting && (_parsed?.title.isNotEmpty ?? false);

  // ------------------------------------------------------------------ UI
  String get _statusText => switch (_state) {
    VoiceState.starting => 'Getting the microphone ready…',
    VoiceState.listening =>
      _lang == 'bn' ? 'শুনছি… বলুন' : 'Listening… go ahead',
    VoiceState.processing => 'Processing…',
    VoiceState.heard => 'Got it — check the details below',
    VoiceState.noSpeech => "Didn't catch that. Tap the mic and try again.",
    VoiceState.permissionDenied => 'Microphone permission needed',
    VoiceState.languageUnavailable =>
      'Bangla voice isn’t available on this phone',
    VoiceState.unavailable => 'Voice input isn’t available',
    VoiceState.error =>
      _message ?? 'Something went wrong with voice input. Please try again.',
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
                      'Speak your task',
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Say what and when — I’ll fill in the details. $example',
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
                        message: 'This phone can’t recognise speech right now. Use the microphone on your keyboard to dictate instead, or type the task.',
                      ),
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
                                  ? 'Your words will appear here…'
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
                                    'TASK',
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
                      _state == VoiceState.listening ? 'Stop' : 'Try again',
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
                    label: const Text('Use this'),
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
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _tapMicOrRetry() async {
    if (_state == VoiceState.permissionDenied || _state == VoiceState.unavailable) {
      return _boot();
    }
    return _tapMic();
  }

  Widget _permissionHelp(ColorScheme scheme) => _HelpCard(
    scheme: scheme,
    message:
        'Allow the microphone so Remindly can hear you. If you chose “Don’t ask again”, turn it on in '
        'Settings → Apps → Remindly → Permissions → Microphone.',
    actions: [
      TextButton(onPressed: _boot, child: const Text('Allow microphone')),
      if (_settingsFailed == false)
        TextButton(
          onPressed: _openSettings,
          child: const Text('Open settings'),
        ),
    ],
  );

  Widget _languageHelp(ColorScheme scheme) => _HelpCard(
    scheme: scheme,
    message:
        'To speak Bangla, install it in your phone’s voice settings (Settings → Google → Voice typing / Speech services → '
        'Languages → Bengali), or use the microphone on your keyboard. You can also speak English.',
    actions: [
      TextButton(
        onPressed: () => _setLanguage('en'),
        child: const Text('Use English'),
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
      label: listening ? 'Stop listening' : 'Start listening',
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

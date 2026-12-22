import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../theme.dart';

const _codeLength = 6;
const _bnToLatinDigit = {
  '০': '0',
  '১': '1',
  '২': '2',
  '৩': '3',
  '৪': '4',
  '৫': '5',
  '৬': '6',
  '৭': '7',
  '৮': '8',
  '৯': '9',
};

/// Turns whatever was typed or pasted into the code's digits: Bangla digits become Latin, and a pasted
/// "Your code is 123 456, valid 10 min" yields 123456.
String extractCode(String raw) {
  final latin = raw.split('').map((c) => _bnToLatinDigit[c] ?? c).join();
  if (latin.length > _codeLength) {
    final run = RegExp(r'(?<!\d)\d{3}[ \-]?\d{3}(?!\d)')
        .firstMatch(latin)
        ?.group(0);
    if (run != null) return run.replaceAll(RegExp(r'\D'), '');
  }
  final digits = latin.replaceAll(RegExp(r'\D'), '');
  return digits.length > _codeLength
      ? digits.substring(0, _codeLength)
      : digits;
}

class _CodeFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final old = oldValue.text;
    // a key pressed on a full code starts a new one instead of being dropped
    final typedOnFull =
        old.length == _codeLength &&
        newValue.text.length > old.length &&
        newValue.text.startsWith(old) &&
        newValue.text.length - old.length < _codeLength;
    final t = extractCode(
      typedOnFull ? newValue.text.substring(old.length) : newValue.text,
    );
    return TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
  }
}

/// The 6-digit e-mail code as six separate boxes. One invisible text field underneath does the typing, so
/// the keyboard, SMS/e-mail autofill and pasting (the whole code, in one go) all just work; long-press the
/// boxes to paste from the clipboard. Boxes slide in, pop when a digit lands, ripple when the code is
/// complete and shake on a wrong code.
class CodeField extends StatefulWidget {
  const CodeField({
    super.key,
    required this.controller,
    this.enabled = true,
    this.error,
    this.autofocus = true,
    this.onChanged,
    this.onSubmitted,
    this.resetSignal = 0,
  });
  final TextEditingController controller;
  final bool enabled, autofocus;
  final String? error;

  /// Change it (e.g. after a wrong code or a resend) to empty all six boxes and put the
  /// cursor back in the first one, so new typing replaces the old digits.
  final int resetSignal;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;

  @override
  State<CodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<CodeField> with TickerProviderStateMixin {
  final _focus = FocusNode();
  late final _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  )..forward();
  late final _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  late final _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
  bool _full = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    _focus.addListener(() => setState(() {}));
    _full = widget.controller.text.length == _codeLength;
  }

  @override
  void didUpdateWidget(CodeField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
    if (widget.error != null && widget.error != old.error) {
      _shake.forward(from: 0);
    }
    if (widget.resetSignal != old.resetSignal) {
      // after this frame: the field may only now be enabled again
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.controller.clear();
        _full = false;
        if (widget.enabled) _focus.requestFocus();
      });
    }
  }

  void _onText() {
    final full = widget.controller.text.length == _codeLength;
    if (full && !_full) _wave.forward(from: 0);
    _full = full;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _focus.dispose();
    _intro.dispose();
    _shake.dispose();
    _wave.dispose();
    _blink.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final code = extractCode(data?.text ?? '');
    if (code.isEmpty || !mounted) return;
    widget.controller.value = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
    widget.onChanged?.call(code);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final accent = AppColors.done(brightness);
    final text = widget.controller.text;
    final hasError = widget.error != null;
    final active = _focus.hasFocus && widget.enabled
        ? text.length.clamp(0, _codeLength - 1)
        : -1;

    final boxes = Semantics(
      label: tr('6-digit code', '৬ সংখ্যার কোড'),
      textField: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? () => _focus.requestFocus() : null,
        onLongPress: widget.enabled ? _paste : null,
        child: Stack(
          children: [
            // the field that really takes the input (invisible, but not removed: keyboard + autofill need it)
            Positioned.fill(
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    key: const ValueKey('code-field'),
                    controller: widget.controller,
                    focusNode: _focus,
                    enabled: widget.enabled,
                    autofocus: widget.autofocus,
                    showCursor: false,
                    enableInteractiveSelection: false,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [_CodeFormatter()],
                    onChanged: widget.onChanged,
                    onSubmitted: (_) => widget.onSubmitted?.call(),
                  ),
                ),
              ),
            ),
            IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_shake, _intro, _wave, _blink]),
                builder: (context, _) {
                  final dx = _shake.isAnimating
                      ? math.sin(_shake.value * math.pi * 5) *
                            9 *
                            (1 - _shake.value)
                      : 0.0;
                  return Transform.translate(
                    offset: Offset(dx, 0),
                    child: Row(
                      children: [
                        for (var i = 0; i < _codeLength; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                            child: _box(
                              i,
                              i < text.length ? text[i] : null,
                              active == i,
                              hasError,
                              accent,
                              scheme,
                              brightness,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    final danger = AppColors.danger(brightness);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        boxes,
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: widget.error == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    widget.error!,
                    key: const ValueKey('code-field-error'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: danger,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _box(
    int i,
    String? digit,
    bool active,
    bool hasError,
    Color accent,
    ColorScheme scheme,
    Brightness brightness,
  ) {
    // staggered entrance
    final t = Curves.easeOutCubic.transform(
      Interval(i * 0.1, (i * 0.1 + 0.5).clamp(0, 1)).transform(_intro.value),
    );
    // a little hop along the row once all six are in
    final w = Interval(
      (i * 0.1).clamp(0, 0.5),
      (i * 0.1 + 0.5).clamp(0, 1),
    ).transform(_wave.value);
    final hop = _wave.isAnimating ? -6 * math.sin(w * math.pi) : 0.0;

    final danger = AppColors.danger(brightness);
    final border = hasError
        ? danger
        : active
        ? accent
        : digit != null
        ? accent.withValues(alpha: 0.55)
        : scheme.outlineVariant;
    final fill = hasError
        ? danger.withValues(alpha: 0.08)
        : digit != null
        ? accent.withValues(alpha: 0.08)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.35);

    return Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, (1 - t) * 10 + hop),
        child: AnimatedContainer(
          key: ValueKey('code-box-$i'),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          height: 58,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: active ? 2.2 : 1.4),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.22),
                      blurRadius: 10,
                    ),
                  ]
                : const [],
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutBack,
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: digit != null
                ? Text(
                    n(digit),
                    key: ValueKey('d$i$digit'),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : active
                ? Opacity(
                    key: ValueKey('c$i'),
                    opacity: 0.25 + 0.75 * _blink.value,
                    child: Container(width: 2, height: 24, color: accent),
                  )
                : SizedBox(key: ValueKey('e$i')),
          ),
        ),
      ),
    );
  }
}

/// "Resend code" text button with a live countdown. [seconds] restarts whenever [epoch] changes.
class ResendButton extends StatefulWidget {
  const ResendButton({
    super.key,
    required this.seconds,
    required this.epoch,
    required this.onResend,
    this.busy = false,
  });
  final int seconds, epoch;
  final bool busy;
  final VoidCallback onResend;

  @override
  State<ResendButton> createState() => _ResendButtonState();
}

class _ResendButtonState extends State<ResendButton> {
  Timer? _timer;
  late int _left = widget.seconds;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(ResendButton old) {
    super.didUpdateWidget(old);
    if (old.epoch != widget.epoch) {
      _left = widget.seconds;
      _start();
    }
  }

  void _start() {
    _timer?.cancel();
    if (_left <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wait = _left > 0;
    return TextButton(
      key: const ValueKey('resend-code'),
      onPressed: wait || widget.busy ? null : widget.onResend,
      child: Text(
        wait
            ? tr(
                'Resend code in ${_left}s',
                '${n(_left)} সেকেন্ড পরে আবার পাঠান',
              )
            : tr('Resend code', 'কোড আবার পাঠান'),
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// Inline error box (same look as the auth sheet's).
class CodeErrorBox extends StatelessWidget {
  const CodeErrorBox(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                message!,
                key: const ValueKey('code-error'),
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
    );
  }
}

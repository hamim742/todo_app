import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../theme.dart';

/// Single large numeric field for the 6-digit e-mail code (digits only, autofill-friendly).
class CodeField extends StatelessWidget {
  const CodeField({
    super.key,
    required this.controller,
    this.enabled = true,
    this.error,
    this.autofocus = true,
    this.onChanged,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final bool enabled, autofocus;
  final String? error;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey('code-field'),
      controller: controller,
      enabled: enabled,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      textAlign: TextAlign.center,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      style: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: 8,
      ),
      onChanged: onChanged,
      onSubmitted: (_) => onSubmitted?.call(),
      decoration: fieldDecoration(
        context,
        tr('6-digit code', '৬ সংখ্যার কোড'),
        error: error,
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

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../theme.dart';
import '../state/app_state.dart';
import '../widgets/app_dialog.dart';
import '../widgets/code_entry.dart';

final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Opens the "Forgot password?" dialog, prefilled with [email] (what the user already typed in the sign-in form).
/// Resolves to true when the password was reset and the user is now signed in.
Future<bool?> showForgotPasswordDialog(
  BuildContext context, {
  String email = '',
}) => showAppDialog<bool>(
  context,
  builder: (_) => ForgotPasswordDialog(initialEmail: email),
);

/// Two steps in one card: enter the e-mail -> we send a 6-digit code -> enter the code + a new password. Success
/// signs the user in.
class ForgotPasswordDialog extends StatefulWidget {
  const ForgotPasswordDialog({super.key, this.initialEmail = ''});
  final String initialEmail;

  @override
  State<ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<ForgotPasswordDialog> {
  late final _email = TextEditingController(text: widget.initialEmail.trim());
  final _code = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false, _resending = false, _show = false;
  String? _fieldError, _error, _sentTo, _passError;
  int _resendSeconds = 60, _resendEpoch = 0;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _pass.dispose();
    super.dispose();
  }

  String get _generic => tr(
    'Something went wrong. Please try again.',
    'কিছু একটা সমস্যা হয়েছে। আবার চেষ্টা করুন।',
  );

  Future<void> _submit() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (!_emailRe.hasMatch(email)) {
      setState(
        () => _fieldError = tr(
          'Enter a valid email address',
          'সঠিক ইমেইল ঠিকানা লিখুন',
        ),
      );
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _fieldError = _error = null;
    });
    CodeRequest r;
    try {
      r = await appState.forgotPassword(email);
    } catch (_) {
      r = CodeRequest(error: _generic);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        _sentTo = email;
        _resendSeconds = r.resendAfter;
        _resendEpoch++;
      } else {
        _error = r.error;
      }
    });
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _error = null;
    });
    final r = await appState.forgotPassword(_sentTo!);
    if (!mounted) return;
    setState(() {
      _resending = false;
      if (r.ok) {
        _resendSeconds = r.resendAfter;
        _resendEpoch++;
        showToast(tr('A new code was sent', 'নতুন কোড পাঠানো হয়েছে'));
      } else {
        _error = r.error;
      }
    });
  }

  Future<void> _reset() async {
    if (_busy) return;
    final code = _code.text.trim(), pass = _pass.text;
    String? codeErr;
    if (code.length != 6) {
      codeErr = tr('Enter the 6-digit code', '৬ সংখ্যার কোডটি লিখুন');
    }
    final passErr = pass.length < 6
        ? tr('At least 6 characters', 'কমপক্ষে ৬ অক্ষর')
        : null;
    if (codeErr != null || passErr != null) {
      setState(() {
        _error = codeErr;
        _passError = passErr;
      });
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = _passError = null;
    });
    AuthOutcome o;
    try {
      o = await appState.resetPassword(
        email: _sentTo!,
        otp: code,
        password: pass,
      );
    } catch (_) {
      o = AuthOutcome(error: _generic);
    }
    if (!mounted) return;
    if (o.ok) {
      Navigator.pop(context, true);
      showToast(
        tr(
          'Password changed · you are signed in',
          'পাসওয়ার্ড বদলানো হয়েছে · আপনি লগইন করা আছেন',
        ),
      );
    } else {
      setState(() {
        _busy = false;
        _error = o.error;
      });
    }
  }

  Widget _form(BuildContext context) => AppDialog(
    key: const ValueKey('forgot-form'),
    icon: Icons.lock_reset_rounded,
    title: tr('Forgot password?', 'পাসওয়ার্ড ভুলে গেছেন?'),
    message: tr(
      "Enter your account's email and we'll send you a 6-digit code to set a new password.",
      'আপনার অ্যাকাউন্টের ইমেইল লিখুন। নতুন পাসওয়ার্ড দেওয়ার জন্য একটি ৬ সংখ্যার কোড পাঠাব।',
    ),
    canPop: !_busy,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _email,
          autofocus: widget.initialEmail.trim().isEmpty,
          enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textInputAction: TextInputAction.send,
          onChanged: (_) {
            if (_fieldError != null || _error != null) {
              setState(() => _fieldError = _error = null);
            }
          },
          onSubmitted: (_) => _submit(),
          decoration: fieldDecoration(
            context,
            tr('Email', 'ইমেইল'),
            error: _fieldError,
            icon: Icons.mail_outline_rounded,
          ),
        ),
        AppDialogError(_error),
      ],
    ),
    actions: AppDialogActions(
      confirmLabel: tr('Send code', 'কোড পাঠান'),
      cancelLabel: tr('Cancel', 'বাতিল'),
      busy: _busy,
      onConfirm: _submit,
      onCancel: () => Navigator.pop(context),
    ),
  );

  Widget _codeStep(BuildContext context) {
    return AppDialog(
      key: const ValueKey('forgot-sent'),
      icon: Icons.mark_email_read_outlined,
      title: tr('Check your email', 'ইমেইল দেখুন'),
      message: tr(
        'We sent a 6-digit code to $_sentTo. It works for ${n(10)} minutes. Check Spam too.',
        '$_sentTo ঠিকানায় একটি ৬ সংখ্যার কোড পাঠিয়েছি। কোডটি ${n(10)} মিনিট কাজ করবে। স্প্যামও দেখুন।',
      ),
      canPop: !_busy,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CodeField(
            controller: _code,
            enabled: !_busy,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pass,
            enabled: !_busy,
            obscureText: !_show,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _reset(),
            decoration:
                fieldDecoration(
                  context,
                  tr('New password', 'নতুন পাসওয়ার্ড'),
                  error: _passError,
                  icon: Icons.lock_outline_rounded,
                ).copyWith(
                  suffixIcon: IconButton(
                    tooltip: _show
                        ? tr('Hide password', 'পাসওয়ার্ড লুকান')
                        : tr('Show password', 'পাসওয়ার্ড দেখান'),
                    icon: Icon(
                      _show
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () => setState(() => _show = !_show),
                  ),
                ),
          ),
          AppDialogError(_error),
          Align(
            child: ResendButton(
              seconds: _resendSeconds,
              epoch: _resendEpoch,
              busy: _busy || _resending,
              onResend: _resend,
            ),
          ),
          TextButton(
            key: const ValueKey('change-email'),
            onPressed: _busy
                ? null
                : () => setState(() {
                    _sentTo = null;
                    _error = _passError = null;
                    _code.clear();
                  }),
            child: Text(tr('Change email', 'ইমেইল বদলান')),
          ),
        ],
      ),
      actions: AppDialogActions(
        confirmLabel: tr('Reset password', 'পাসওয়ার্ড বদলান'),
        cancelLabel: tr('Cancel', 'বাতিল'),
        busy: _busy,
        onConfirm: _reset,
        onCancel: () => Navigator.pop(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 220),
    switchInCurve: Curves.easeOutCubic,
    child: _sentTo == null ? _form(context) : _codeStep(context),
  );
}

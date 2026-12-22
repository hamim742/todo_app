import 'dart:async';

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

enum _Step { email, code, verified, password }

/// Three steps in one card: e-mail -> 6-digit code (own screen) -> new password. The code step trades the code for a
/// short-lived reset ticket; the last step uses the ticket to set the password and signs the user in.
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
  final _confirm = TextEditingController();
  _Step _step = _Step.email;
  bool _busy = false, _resending = false, _show = false;
  String? _fieldError, _error, _sentTo, _passError, _confirmError, _ticket;
  int _resendSeconds = 60, _resendEpoch = 0;

  /// Bumped after a wrong code or a resend: empties the code boxes.
  int _codeReset = 0;
  Timer? _advance;

  @override
  void dispose() {
    _advance?.cancel();
    _email.dispose();
    _code.dispose();
    _pass.dispose();
    _confirm.dispose();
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
        _step = _Step.code;
        _code.clear();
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
        _codeReset++;
        showToast(tr('A new code was sent', 'নতুন কোড পাঠানো হয়েছে'));
      } else {
        _error = r.error;
      }
    });
  }

  Future<void> _verifyCode() async {
    if (_busy) return;
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(
        () => _error = tr('Enter the 6-digit code', '৬ সংখ্যার কোডটি লিখুন'),
      );
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    ({String? error, String? token}) r;
    try {
      r = await appState.verifyResetOtp(email: _sentTo!, otp: code);
    } catch (_) {
      r = (error: _generic, token: null);
    }
    if (!mounted) return;
    if (r.token == null) {
      setState(() {
        _busy = false;
        _error = r.error ?? _generic;
        _codeReset++;
      });
      return;
    }
    setState(() {
      _busy = false;
      _ticket = r.token;
      _step = _Step.verified;
    });
    _advance = Timer(const Duration(milliseconds: 1100), _toPassword);
  }

  void _toPassword() {
    _advance?.cancel();
    if (!mounted || _step != _Step.verified) return;
    setState(() => _step = _Step.password);
  }

  Future<void> _save() async {
    if (_busy) return;
    final pass = _pass.text;
    final passErr = pass.length < 6
        ? tr('At least 6 characters', 'কমপক্ষে ৬ অক্ষর')
        : null;
    final confirmErr = passErr == null && _confirm.text != pass
        ? tr('Passwords do not match', 'পাসওয়ার্ড দুটি মিলছে না')
        : null;
    if (passErr != null || confirmErr != null) {
      setState(() {
        _passError = passErr;
        _confirmError = confirmErr;
      });
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = _passError = _confirmError = null;
    });
    AuthOutcome o;
    try {
      o = await appState.resetPassword(resetToken: _ticket!, password: pass);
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
    } else if (o.statusCode == 400) {
      // the reset ticket ran out: start again from the e-mail
      setState(() {
        _busy = false;
        _step = _Step.email;
        _ticket = null;
        _pass.clear();
        _confirm.clear();
        _code.clear();
        _error = tr(
          'Your reset session expired. Please start again.',
          'রিসেটের সময় শেষ হয়ে গেছে। আবার শুরু করুন।',
        );
      });
    } else {
      setState(() {
        _busy = false;
        _error = o.error;
      });
    }
  }

  Widget _emailStep(BuildContext context) => AppDialog(
    key: const ValueKey('forgot-form'),
    icon: Icons.lock_reset_rounded,
    title: tr('Forgot password?', 'পাসওয়ার্ড ভুলে গেছেন?'),
    message: tr(
      "Enter your account's email and we'll send you a 6-digit code.",
      'আপনার অ্যাকাউন্টের ইমেইল লিখুন। আমরা একটি ৬ সংখ্যার কোড পাঠাব।',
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

  Widget _codeStep(BuildContext context) => AppDialog(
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
          resetSignal: _codeReset,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: _verifyCode,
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
                  _step = _Step.email;
                  _error = null;
                  _code.clear();
                }),
          child: Text(tr('Change email', 'ইমেইল বদলান')),
        ),
      ],
    ),
    actions: AppDialogActions(
      confirmLabel: tr('Verify', 'ভেরিফাই করুন'),
      cancelLabel: tr('Cancel', 'বাতিল'),
      busy: _busy,
      onConfirm: _verifyCode,
      onCancel: () => Navigator.pop(context),
    ),
  );

  Widget _verifiedStep(BuildContext context) => AppDialog(
    key: const ValueKey('forgot-verified'),
    icon: Icons.check_circle_outline_rounded,
    title: tr('Code verified', 'কোড ঠিক আছে'),
    message: tr('Now choose a new password.', 'এবার নতুন পাসওয়ার্ড বেছে নিন।'),
    actions: AppDialogActions(
      confirmLabel: tr('Continue', 'এগিয়ে যান'),
      cancelLabel: null,
      onConfirm: _toPassword,
    ),
  );

  InputDecoration _passDecoration(
    BuildContext context,
    String label,
    String? error,
  ) =>
      fieldDecoration(
        context,
        label,
        error: error,
        icon: Icons.lock_outline_rounded,
      ).copyWith(
        suffixIcon: IconButton(
          tooltip: _show
              ? tr('Hide password', 'পাসওয়ার্ড লুকান')
              : tr('Show password', 'পাসওয়ার্ড দেখান'),
          icon: Icon(
            _show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          ),
          onPressed: () => setState(() => _show = !_show),
        ),
      );

  Widget _passwordStep(BuildContext context) => AppDialog(
    key: const ValueKey('forgot-password-step'),
    icon: Icons.lock_outline_rounded,
    title: tr('New password', 'নতুন পাসওয়ার্ড'),
    message: tr(
      'Choose a new password for your account.',
      'আপনার অ্যাকাউন্টের জন্য নতুন পাসওয়ার্ড দিন।',
    ),
    canPop: !_busy,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('new-password'),
          controller: _pass,
          enabled: !_busy,
          autofocus: true,
          obscureText: !_show,
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            if (_passError != null) setState(() => _passError = null);
          },
          decoration: _passDecoration(
            context,
            tr('New password', 'নতুন পাসওয়ার্ড'),
            _passError,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('confirm-password'),
          controller: _confirm,
          enabled: !_busy,
          obscureText: !_show,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_confirmError != null) setState(() => _confirmError = null);
          },
          onSubmitted: (_) => _save(),
          decoration: _passDecoration(
            context,
            tr('Confirm password', 'পাসওয়ার্ড আবার লিখুন'),
            _confirmError,
          ),
        ),
        AppDialogError(_error),
      ],
    ),
    actions: AppDialogActions(
      confirmLabel: tr('Save', 'সংরক্ষণ'),
      cancelLabel: tr('Cancel', 'বাতিল'),
      busy: _busy,
      onConfirm: _save,
      onCancel: () => Navigator.pop(context),
    ),
  );

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 220),
    switchInCurve: Curves.easeOutCubic,
    child: switch (_step) {
      _Step.email => _emailStep(context),
      _Step.code => _codeStep(context),
      _Step.verified => _verifiedStep(context),
      _Step.password => _passwordStep(context),
    },
  );
}

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/app_dialog.dart';

final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Opens the "Forgot password?" dialog, prefilled with [email] (what the user already typed in the sign-in form).
Future<void> showForgotPasswordDialog(
  BuildContext context, {
  String email = '',
}) => showAppDialog<void>(
  context,
  builder: (_) => ForgotPasswordDialog(initialEmail: email),
);

/// Two steps in one card: enter the e-mail → "check your email (and Spam)". The reset link in the e-mail opens the
/// website, where the new password is set; the user then signs in here with it.
class ForgotPasswordDialog extends StatefulWidget {
  const ForgotPasswordDialog({super.key, this.initialEmail = '', this.send});
  final String initialEmail;

  /// Sends the request; returns an error message or null. Defaults to [AppState.forgotPassword] (tests inject one).
  final Future<String?> Function(String email)? send;

  @override
  State<ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<ForgotPasswordDialog> {
  late final _email = TextEditingController(text: widget.initialEmail.trim());
  bool _busy = false;
  String? _fieldError, _error, _sentTo;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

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
    String? err;
    try {
      err = await (widget.send ?? appState.forgotPassword)(email);
    } catch (_) {
      err = tr(
        'Something went wrong. Please try again.',
        'কিছু একটা সমস্যা হয়েছে। আবার চেষ্টা করুন।',
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (err == null) {
        _sentTo = email;
      } else {
        _error = err;
      }
    });
  }

  Widget _form(BuildContext context) => AppDialog(
    key: const ValueKey('forgot-form'),
    icon: Icons.lock_reset_rounded,
    title: tr('Forgot password?', 'পাসওয়ার্ড ভুলে গেছেন?'),
    message: tr(
      "Enter your account's email and we'll send you a link to set a new password.",
      'আপনার অ্যাকাউন্টের ইমেইল লিখুন। নতুন পাসওয়ার্ড দেওয়ার জন্য একটি লিংক পাঠাব।',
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
      confirmLabel: tr('Send link', 'লিংক পাঠান'),
      cancelLabel: tr('Cancel', 'বাতিল'),
      busy: _busy,
      onConfirm: _submit,
      onCancel: () => Navigator.pop(context),
    ),
  );

  Widget _sent(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppDialog(
      key: const ValueKey('forgot-sent'),
      icon: Icons.mark_email_read_outlined,
      title: tr('Check your email', 'ইমেইল দেখুন'),
      message: tr(
        'If an account exists for $_sentTo, we have sent it a link to set a new password. The link works for 30 minutes.',
        '$_sentTo ঠিকানায় অ্যাকাউন্ট থাকলে নতুন পাসওয়ার্ড দেওয়ার একটি লিংক পাঠানো হয়েছে। লিংকটি ${n(30)} মিনিট কাজ করবে।',
      ),
      content: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _tip(
              context,
              Icons.report_gmailerrorred_outlined,
              tr(
                "Don't see it? Check the Spam folder too.",
                'ইমেইল না পেলে স্প্যাম (Spam) ফোল্ডারও দেখুন।',
              ),
            ),
            const SizedBox(height: 10),
            _tip(
              context,
              Icons.open_in_browser_rounded,
              tr(
                'The link opens the Shomoymoto website. Set your new password there, then sign in here with it.',
                'লিংকটি সময়মতো-র ওয়েবসাইটে খুলবে। সেখানে নতুন পাসওয়ার্ড দিন, তারপর সেই পাসওয়ার্ড দিয়ে এখানে সাইন ইন করুন।',
              ),
            ),
          ],
        ),
      ),
      actions: AppDialogActions(
        confirmLabel: tr('OK', 'ঠিক আছে'),
        cancelLabel: null,
        onConfirm: () => Navigator.pop(context),
      ),
    );
  }

  Widget _tip(BuildContext context, IconData icon, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 220),
    switchInCurve: Curves.easeOutCubic,
    child: _sentTo == null ? _form(context) : _sent(context),
  );
}

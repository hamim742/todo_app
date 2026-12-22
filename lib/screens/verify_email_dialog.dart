import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../widgets/app_dialog.dart';
import '../widgets/code_entry.dart';

/// Enter the 6-digit code that was e-mailed to the signed-in account. Resolves to true once the address is confirmed.
Future<bool?> showVerifyEmailDialog(
  BuildContext context, {
  required String email,
  int resendSeconds = 60,
}) => showAppDialog<bool>(
  context,
  builder: (_) => VerifyEmailDialog(email: email, resendSeconds: resendSeconds),
);

class VerifyEmailDialog extends StatefulWidget {
  const VerifyEmailDialog({
    super.key,
    required this.email,
    this.resendSeconds = 60,
  });
  final String email;
  final int resendSeconds;

  @override
  State<VerifyEmailDialog> createState() => _VerifyEmailDialogState();
}

class _VerifyEmailDialogState extends State<VerifyEmailDialog> {
  final _code = TextEditingController();
  bool _busy = false, _resending = false;
  String? _error;
  late int _resendSeconds = widget.resendSeconds;
  int _epoch = 0;

  /// Bumped after a wrong code or a resend: empties the code boxes.
  int _codeReset = 0;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy) return;
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(
        () => _error = tr('Enter the 6-digit code', '৬ সংখ্যার কোডটি লিখুন'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await appState.verifyEmailCode(code);
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = err;
        _codeReset++;
      });
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _error = null;
    });
    final r = await appState.sendVerificationCode();
    if (!mounted) return;
    if (r.ok && !r.sent) {
      Navigator.pop(context, true); // already confirmed elsewhere
      return;
    }
    setState(() {
      _resending = false;
      if (r.ok) {
        _resendSeconds = r.resendAfter;
        _epoch++;
        _codeReset++;
        showToast(tr('A new code was sent', 'নতুন কোড পাঠানো হয়েছে'));
      } else {
        _error = r.error;
      }
    });
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    key: const ValueKey('verify-email-dialog'),
    icon: Icons.mark_email_read_outlined,
    title: tr('Confirm your email', 'ইমেইল ভেরিফাই করুন'),
    message: tr(
      'We sent a 6-digit code to ${widget.email}. Check Spam too.',
      '${widget.email} ঠিকানায় একটি ৬ সংখ্যার কোড পাঠিয়েছি। স্প্যামও দেখুন।',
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
          onSubmitted: _verify,
        ),
        AppDialogError(_error),
        Align(
          child: ResendButton(
            seconds: _resendSeconds,
            epoch: _epoch,
            busy: _busy || _resending,
            onResend: _resend,
          ),
        ),
      ],
    ),
    actions: AppDialogActions(
      confirmLabel: tr('Verify', 'ভেরিফাই করুন'),
      cancelLabel: tr('Cancel', 'বাতিল'),
      busy: _busy,
      onConfirm: _verify,
      onCancel: () => Navigator.pop(context),
    ),
  );
}

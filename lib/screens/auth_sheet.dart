import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../theme.dart';
import '../widgets/code_entry.dart';
import '../widgets/legal_links.dart';
import '../l10n/lang.dart';
import 'forgot_password_dialog.dart';

Future<void> showAuthSheet(BuildContext context, {required bool signUp}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => AuthSheet(initialSignUp: signUp),
  );
}

final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Create-account / sign-in form. Owns its controllers and checks `mounted` after every await.
class AuthSheet extends StatefulWidget {
  const AuthSheet({super.key, required this.initialSignUp});
  final bool initialSignUp;

  @override
  State<AuthSheet> createState() => _AuthSheetState();
}

class _AuthSheetState extends State<AuthSheet> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late bool _signUp = widget.initialSignUp;
  bool _show = false, _busy = false, _bring = true, _agree = false;
  String? _nameErr, _emailErr, _passErr, _agreeErr, _error;

  // Sign-up step 2: the 6-digit code that was e-mailed to [_codeEmail].
  String? _codeEmail;
  final _code = TextEditingController();
  int _resendSeconds = 60, _resendEpoch = 0;
  bool _resending = false;
  String? _codeError;

  /// Bumped after a wrong code or a resend: empties the code boxes.
  int _codeReset = 0;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  int get _deviceTasks => appState.isGuest ? appState.tasks.length : 0;

  Future<void> _submit() async {
    final name = _name.text.trim(),
        email = _email.text.trim(),
        pass = _password.text;
    setState(() {
      _nameErr = _signUp && name.isEmpty
          ? tr('Enter your name', 'আপনার নাম লিখুন')
          : null;
      _emailErr = !_emailRe.hasMatch(email)
          ? tr('Enter a valid email address', 'সঠিক ইমেইল ঠিকানা লিখুন')
          : null;
      _passErr = pass.length < 6
          ? tr('At least 6 characters', 'কমপক্ষে ৬ অক্ষর')
          : null;
      _agreeErr = _signUp && !_agree
          ? tr(
              'Please accept the Terms of Service and Privacy Policy to continue',
              'চালিয়ে যেতে ব্যবহারের শর্তাবলি ও গোপনীয়তা নীতি মেনে নিন',
            )
          : null;
      _error = null;
    });
    if (_nameErr != null ||
        _emailErr != null ||
        _passErr != null ||
        _agreeErr != null) {
      return;
    }

    setState(() => _busy = true);
    if (_signUp) {
      final r = await appState.startSignup(
        name: name,
        email: email,
        password: pass,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (r.ok) {
          _codeEmail = email;
          _resendSeconds = r.resendAfter;
          _resendEpoch++;
          _code.clear();
          _codeError = null;
        } else {
          _error = r.error;
        }
      });
      return;
    }
    final outcome = await appState.signIn(
      email: email,
      password: pass,
      bringTasks: _bring && _deviceTasks > 0,
    );
    if (!mounted) return;
    if (outcome.ok) {
      Navigator.pop(context);
      showToast(
        outcome.merged > 0
            ? tr(
                'Signed in · ${outcome.merged} task${outcome.merged == 1 ? '' : 's'} moved',
                'লগইন হয়েছে · ${n(outcome.merged)}টি কাজ যুক্ত হয়েছে',
              )
            : tr('Signed in', 'লগইন হয়েছে'),
      );
    } else {
      setState(() {
        _busy = false;
        _error = outcome.error;
      });
    }
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(
        () =>
            _codeError = tr('Enter the 6-digit code', '৬ সংখ্যার কোডটি লিখুন'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _codeError = null;
    });
    final o = await appState.verifySignup(email: _codeEmail!, otp: code);
    if (!mounted) return;
    if (o.ok) {
      Navigator.pop(context);
      showToast(
        tr(
          'Account created · your tasks are now synced',
          'অ্যাকাউন্ট খোলা হয়েছে · আপনার কাজগুলো এখন সিঙ্ক হচ্ছে',
        ),
      );
    } else {
      setState(() {
        _busy = false;
        _codeError = o.error;
        _codeReset++;
      });
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _codeError = null;
    });
    final r = await appState.resendSignupCode(_codeEmail!);
    if (!mounted) return;
    setState(() {
      _resending = false;
      if (r.ok) {
        _resendSeconds = r.resendAfter;
        _resendEpoch++;
        _codeReset++;
        showToast(tr('A new code was sent', 'নতুন কোড পাঠানো হয়েছে'));
      } else {
        _codeError = r.error;
      }
    });
  }

  Widget _codeStep(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('signup-code-step'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Check your email', 'ইমেইল দেখুন'),
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            'We sent a 6-digit code to $_codeEmail. It works for ${n(10)} minutes. Check Spam too.',
            '$_codeEmail ঠিকানায় একটি ৬ সংখ্যার কোড পাঠিয়েছি। কোডটি ${n(10)} মিনিট কাজ করবে। স্প্যামও দেখুন।',
          ),
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 18),
        CodeField(
          controller: _code,
          enabled: !_busy,
          error: _codeError,
          resetSignal: _codeReset,
          onChanged: (_) {
            if (_codeError != null) setState(() => _codeError = null);
          },
          onSubmitted: _busy ? null : _verify,
        ),
        const SizedBox(height: 14),
        FilledButton(
          key: const ValueKey('verify-code'),
          onPressed: _busy ? null : _verify,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: _busy
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              : Text(
                  tr('Verify', 'ভেরিফাই করুন'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
        ResendButton(
          seconds: _resendSeconds,
          epoch: _resendEpoch,
          busy: _busy || _resending,
          onResend: _resend,
        ),
        TextButton(
          key: const ValueKey('change-email'),
          onPressed: _busy
              ? null
              : () => setState(() {
                  _codeEmail = null;
                  _codeError = null;
                }),
          child: Text(tr('Change email', 'ইমেইল বদলান')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_codeEmail != null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          // keyboard, or the system navigation bar under the sheet
          MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom +
              20,
        ),
        child: SingleChildScrollView(child: _codeStep(context)),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        // keyboard, or the system navigation bar under the sheet
        MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom +
            20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _signUp
                  ? tr('Create your account', 'আপনার অ্যাকাউন্ট খুলুন')
                  : tr('Welcome back', 'আবার দেখা হলো'),
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              _signUp
                  ? tr(
                      'Your current tasks stay and start syncing across your devices.',
                      'এখন যে কাজগুলো আছে সেগুলো থাকবে, আর সব ডিভাইসে সিঙ্ক হবে।',
                    )
                  : tr(
                      'Sign in to get your tasks on this device.',
                      'এই ডিভাইসে আপনার কাজ পেতে লগইন করুন।',
                    ),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
            ),
            if (_signUp) ...[
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: fieldDecoration(
                  context,
                  tr('Name', 'নাম'),
                  error: _nameErr,
                  icon: Icons.person_outline_rounded,
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: fieldDecoration(
                context,
                tr('Email', 'ইমেইল'),
                error: _emailErr,
                icon: Icons.mail_outline_rounded,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: !_show,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _busy ? null : _submit(),
              decoration:
                  fieldDecoration(
                    context,
                    tr('Password', 'পাসওয়ার্ড'),
                    error: _passErr,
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
            if (!_signUp)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey('forgot-password'),
                  onPressed: _busy
                      ? null
                      : () async {
                          final ok = await showForgotPasswordDialog(
                            context,
                            email: _email.text,
                          );
                          if (ok == true && context.mounted) {
                            Navigator.pop(context);
                          }
                        },
                  child: Text(
                    tr('Forgot password?', 'পাসওয়ার্ড ভুলে গেছেন?'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            if (!_signUp && _deviceTasks > 0)
              CheckboxListTile(
                value: _bring,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (v) => setState(() => _bring = v ?? true),
                title: Text(
                  tr(
                    'Bring my $_deviceTasks task${_deviceTasks == 1 ? '' : 's'} from this phone into my account',
                    'এই ফোনের ${n(_deviceTasks)}টি কাজ আমার অ্যাকাউন্টে নিয়ে যান',
                  ),
                ),
              ),
            if (_signUp) ...[
              const SizedBox(height: 6),
              CheckboxListTile(
                value: _agree,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: _busy
                    ? null
                    : (v) => setState(() {
                        _agree = v ?? false;
                        if (_agree) _agreeErr = null;
                      }),
                title: LegalLinksText(
                  prefix: tr('I agree to the ', 'আমি '),
                  suffix: tr('.', 'তে সম্মত।'),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                child: _agreeErr == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 4),
                        child: Text(
                          _agreeErr!,
                          style: TextStyle(color: scheme.error, fontSize: 12.5),
                        ),
                      ),
              ),
            ] else
              Padding(
                padding: EdgeInsets.only(top: 12),
                child: LegalLinksText(
                  prefix: tr(
                    'By continuing you agree to our ',
                    'চালিয়ে গেলে আপনি আমাদের ',
                  ),
                ),
              ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _busy
                    ? const SizedBox(
                        key: ValueKey('busy'),
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : Text(
                        _signUp
                            ? tr('Create account', 'অ্যাকাউন্ট খুলুন')
                            : tr('Sign in', 'লগইন'),
                        key: const ValueKey('label'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _signUp = !_signUp;
                      _error = _nameErr = _emailErr = _passErr = _agreeErr =
                          null;
                    }),
              child: Text(
                _signUp
                    ? tr(
                        'I already have an account',
                        'আমার আগে থেকেই অ্যাকাউন্ট আছে',
                      )
                    : tr('Create a new account', 'নতুন অ্যাকাউন্ট খুলুন'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

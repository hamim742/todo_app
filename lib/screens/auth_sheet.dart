import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../theme.dart';
import '../widgets/legal_links.dart';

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

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  int get _deviceTasks => appState.isGuest ? appState.tasks.length : 0;

  Future<void> _submit() async {
    final name = _name.text.trim(), email = _email.text.trim(), pass = _password.text;
    setState(() {
      _nameErr = _signUp && name.isEmpty ? 'Enter your name' : null;
      _emailErr = !_emailRe.hasMatch(email) ? 'Enter a valid email address' : null;
      _passErr = pass.length < 6 ? 'At least 6 characters' : null;
      _agreeErr = _signUp && !_agree ? 'Please accept the Terms of Service and Privacy Policy to continue' : null;
      _error = null;
    });
    if (_nameErr != null || _emailErr != null || _passErr != null || _agreeErr != null) return;

    setState(() => _busy = true);
    final outcome = _signUp
        ? await appState.createAccount(name: name, email: email, password: pass)
        : await appState.signIn(email: email, password: pass, bringTasks: _bring && _deviceTasks > 0);
    if (!mounted) return;
    if (outcome.ok) {
      Navigator.pop(context);
      showToast(_signUp
          ? 'Account created · your tasks are now synced'
          : outcome.merged > 0
              ? 'Signed in · ${outcome.merged} task${outcome.merged == 1 ? '' : 's'} moved'
              : 'Signed in');
    } else {
      setState(() {
        _busy = false;
        _error = outcome.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_signUp ? 'Create your account' : 'Welcome back',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              _signUp
                  ? 'Your current tasks stay and start syncing across your devices.'
                  : 'Sign in to get your tasks on this device.',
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
                      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(14)),
                      child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
                    ),
            ),
            if (_signUp) ...[
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: fieldDecoration(context, 'Name', error: _nameErr, icon: Icons.person_outline_rounded),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: fieldDecoration(context, 'Email', error: _emailErr, icon: Icons.mail_outline_rounded),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: !_show,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _busy ? null : _submit(),
              decoration: fieldDecoration(context, 'Password', error: _passErr, icon: Icons.lock_outline_rounded).copyWith(
                suffixIcon: IconButton(
                  tooltip: _show ? 'Hide password' : 'Show password',
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            if (!_signUp && _deviceTasks > 0)
              CheckboxListTile(
                value: _bring,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (v) => setState(() => _bring = v ?? true),
                title: Text('Bring my $_deviceTasks task${_deviceTasks == 1 ? '' : 's'} from this phone into my account'),
              ),
            if (_signUp) ...[
              const SizedBox(height: 6),
              CheckboxListTile(
                value: _agree,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: _busy ? null : (v) => setState(() {
                      _agree = v ?? false;
                      if (_agree) _agreeErr = null;
                    }),
                title: const LegalLinksText(prefix: 'I agree to the '),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                child: _agreeErr == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 4),
                        child: Text(_agreeErr!, style: TextStyle(color: scheme.error, fontSize: 12.5)),
                      ),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LegalLinksText(prefix: 'By continuing you agree to our '),
              ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _busy
                    ? const SizedBox(key: ValueKey('busy'), height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : Text(_signUp ? 'Create account' : 'Sign in',
                        key: const ValueKey('label'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _signUp = !_signUp;
                        _error = _nameErr = _emailErr = _passErr = _agreeErr = null;
                      }),
              child: Text(_signUp ? 'I already have an account' : 'Create a new account'),
            ),
          ],
        ),
      ),
    );
  }
}

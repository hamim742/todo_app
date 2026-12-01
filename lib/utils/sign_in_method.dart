import '../l10n/lang.dart';

/// How the user signed in THIS time (persisted); the account type alone can't say it, because one account can
/// have both a password and Google linked.
const kSignInMethodKey = 'signInMethod';
const signInMethodEmail = 'email';
const signInMethodGoogle = 'google';

/// What the Settings hero pill shows.
enum SignInPill { google, email, both }

/// Single source of truth for the hero pill.
/// - [method] known: exactly what the user used this time.
/// - [method] unknown (a session saved before the method was recorded): derive it from the account.
SignInPill signInPillFor({
  required String? method,
  required String provider,
  required bool hasGoogle,
}) {
  if (method == signInMethodGoogle) return SignInPill.google;
  if (method == signInMethodEmail) return SignInPill.email;
  if (provider == 'google') return SignInPill.google;
  if (provider == 'password' && hasGoogle) return SignInPill.both;
  return SignInPill.email;
}

/// The explanatory line in the Account group (null: nothing to say).
enum AccountNote { googleOnly, passwordAndGoogle }

AccountNote? accountNoteFor({
  required String provider,
  required bool hasGoogle,
}) {
  if (provider == 'google') return AccountNote.googleOnly;
  if (provider == 'password' && hasGoogle) return AccountNote.passwordAndGoogle;
  return null;
}

String accountNoteText(AccountNote note) => switch (note) {
  AccountNote.googleOnly => tr(
    "You sign in with Google — there's no separate password to manage.",
    'আপনি Google দিয়ে সাইন ইন করেন — আলাদা কোনো পাসওয়ার্ড নেই।',
  ),
  AccountNote.passwordAndGoogle => tr(
    'This account has both a password and Google sign-in — you can use either.',
    'এই অ্যাকাউন্টে পাসওয়ার্ড ও Google সাইন-ইন দুটোই আছে — যেকোনোটা ব্যবহার করতে পারেন।',
  ),
};

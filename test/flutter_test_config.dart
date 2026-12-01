import 'dart:async';

import 'package:app/l10n/lang.dart';
import 'package:app/state/app_state.dart';

/// Runs before every test file. The product defaults to Bangla for new installs; the existing suite was written
/// against the English UI, so tests start in English explicitly. Bangla-specific tests switch to [AppLang.bn].
/// The first-run welcome tour is off by default (it would cover the screens under test); its own tests turn it on.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  defaultAppLang = AppLang.en;
  appLang.value = AppLang.en;
  AppState.onboardingEnabled = false;
  await testMain();
}

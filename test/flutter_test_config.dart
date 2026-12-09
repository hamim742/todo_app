import 'dart:async';

import 'package:app/l10n/lang.dart';
import 'package:app/state/app_state.dart';

/// Runs before every test file. The product defaults to Bangla for new installs; the existing suite was written
/// against the English UI, so tests start in English explicitly. Bangla-specific tests switch to [AppLang.bn].
/// The first-run welcome tour is off by default (it would cover the screens under test); its own tests turn it on.
/// Ramadan mode's clock is pinned to a day far from Ramadan so the Today screen doesn't depend on the real date.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  defaultAppLang = AppLang.en;
  appLang.value = AppLang.en;
  AppState.onboardingEnabled = false;
  AppState.clock = () => DateTime(2026, 9, 1, 10);
  await testMain();
}

import 'dart:async';

import 'package:app/l10n/lang.dart';

/// Runs before every test file. The product defaults to Bangla for new installs; the existing suite was written
/// against the English UI, so tests start in English explicitly. Bangla-specific tests switch to [AppLang.bn].
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  defaultAppLang = AppLang.en;
  appLang.value = AppLang.en;
  await testMain();
}

import 'package:material_ui/material_ui.dart';

import 'utils/dates.dart';

class AppColors {
  static const indigo = Color(0xFF5B5BD6);
  static const violet = Color(0xFF8B5CF6);
  static const teal = Color(0xFF0D9488);
  static const rose = Color(0xFFE11D48);
  static const slate = Color(0xFF64748B);
  static const sky = Color(0xFF0EA5E9);
  static const amber = Color(0xFFF59E0B);
  static const green = Color(0xFF16A34A);
}

Color sectionColor(DaySection s) => switch (s) {
      DaySection.overdue => AppColors.rose,
      DaySection.today => AppColors.indigo,
      DaySection.tomorrow => AppColors.teal,
      DaySection.later => AppColors.slate,
    };

Color priorityColor(String p) => switch (p) {
      'high' => AppColors.rose,
      'low' => AppColors.sky,
      _ => AppColors.amber,
    };

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.indigo, brightness: brightness);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: scheme.onSurface),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(fontSize: 11, fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}

InputDecoration fieldDecoration(BuildContext context, String label, {String? error, IconData? icon, String? hint}) {
  final scheme = Theme.of(context).colorScheme;
  OutlineInputBorder border(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: error,
    prefixIcon: icon == null ? null : Icon(icon),
    filled: true,
    fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
    border: border(Colors.transparent),
    enabledBorder: border(Colors.transparent),
    focusedBorder: border(scheme.primary, 1.6),
    errorBorder: border(scheme.error),
    focusedErrorBorder: border(scheme.error, 1.6),
  );
}

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import 'utils/dates.dart';

/// The app's font (Bangla + Latin). Repeat it in any button `textStyle`: those replace the theme font.
const kAppFont = 'HindSiliguri';

/// The app palette. Four brand colours + blue-grey neutrals derived from NAVY, plus two
/// semantic colours (rose = overdue/delete/error, amber = late/snooze/warning) that are
/// intentionally NOT part of the brand palette. There is no green: "done / success / progress" use the palette.
class AppColors {
  // brand
  static const navy = Color(0xFF1B365D);
  static const blue = Color(0xFF005A9C);
  static const sky = Color(0xFF60C1E5);
  static const aqua = Color(0xFFA0E0EF);

  // darker sky for text/icons on light surfaces (sky itself is too pale there)
  static const skyDeep = Color(0xFF176B8D);

  // neutrals (light)
  static const lightBg = Color(0xFFF4F8FB);
  static const lightOutline = Color(0xFFD5E1EB);
  static const lightTextSecondary = Color(0xFF475C72);
  static const aquaSoft = Color(0xFFDDF1F9); // aqua tint for soft fills

  // neutrals (dark)
  static const darkBg = Color(0xFF0A1426);
  static const darkSurface = Color(0xFF14213A);
  static const darkContainer = Color(0xFF1B2B47);
  static const darkOutline = Color(0xFF1F3047);
  static const darkText = Color(0xFFEAF2F8);

  // semantic (kept outside the brand palette)
  static const rose = Color(0xFFE11D48);
  static const amber = Color(0xFFF59E0B);

  /// Text/icon-safe versions: deep amber on light surfaces (5:1), a lighter rose on dark ones (6.8:1).
  static const amberDeep = Color(0xFFB45309);
  static const roseOnDark = Color(0xFFFB7185);

  /// "Warning / offline / snooze" for text and icons.
  static Color warn(Brightness b) => b == Brightness.dark ? amber : amberDeep;

  /// "Overdue / missed / error" for text and icons.
  static Color danger(Brightness b) => b == Brightness.dark ? roseOnDark : rose;

  /// Blue-grey for "later" days.
  static const slate = lightTextSecondary;

  /// Hero / progress / completed cards. The light end is a deep sky (white text stays above 4.5:1 everywhere).
  static const heroGradient = LinearGradient(
    colors: [navy, blue, Color(0xFF0E7AA8)],
    stops: [0.0, 0.6, 1.0],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// "Done / success / progress": BLUE on light, SKY on dark.
  static Color done(Brightness b) => b == Brightness.dark ? sky : blue;

  /// Soft pill colours for positive states ("On time", "Done", "Synced", "Allowed", "Achieved"):
  /// an AQUA tint with blue text on light, a navy fill with aqua text on dark.
  static (Color bg, Color fg) softPill(Brightness b) =>
      b == Brightness.dark ? (navy, aqua) : (aquaSoft, blue);

  /// Progress rings / bars: BLUE → SKY.
  static const progressGradient = LinearGradient(colors: [blue, sky]);

  /// Accent for "Today": BLUE on light, SKY on dark (so it stays readable).
  static Color today(Brightness b) => b == Brightness.dark ? sky : blue;

  /// Accent for "Tomorrow": deep sky on light, AQUA on dark.
  static Color tomorrow(Brightness b) => b == Brightness.dark ? aqua : skyDeep;

  /// Text/icon colour that reads well on top of [fill] (navy on light fills, white on dark ones).
  static Color onAccent(Color fill) =>
      fill.computeLuminance() > 0.45 ? navy : Colors.white;

  /// Solid fill for small "Tomorrow" badges.
  static Color tomorrowFill(Brightness b) =>
      b == Brightness.dark ? sky : skyDeep;

  /// Text-safe "later days" colour.
  static Color later(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF9FB3C8) : lightTextSecondary;
}

Color sectionColor(DaySection s, Brightness b) => switch (s) {
  DaySection.overdue => AppColors.danger(b),
  DaySection.today => AppColors.today(b),
  DaySection.tomorrow => AppColors.tomorrow(b),
  DaySection.later => AppColors.later(b),
};

/// Priority stripe / dot. Pass the brightness so the colour keeps 3:1 against the surface.
Color priorityColor(String p, [Brightness b = Brightness.light]) => switch (p) {
  'high' => AppColors.danger(b),
  'low' => b == Brightness.dark ? AppColors.sky : AppColors.skyDeep,
  _ => AppColors.warn(b),
};

const ColorScheme lightScheme = ColorScheme(
  brightness: Brightness.light,
  primary: AppColors.blue,
  onPrimary: Colors.white,
  primaryContainer: AppColors.aquaSoft,
  onPrimaryContainer: AppColors.navy,
  secondary: AppColors.skyDeep,
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFCBEAF5),
  onSecondaryContainer: AppColors.navy,
  tertiary: AppColors.navy,
  onTertiary: Colors.white,
  tertiaryContainer: Color(0xFFD6E2F0),
  onTertiaryContainer: AppColors.navy,
  error: AppColors.rose,
  onError: Colors.white,
  errorContainer: Color(0xFFFFE4E9),
  onErrorContainer: Color(0xFF7F1D2D),
  surface: AppColors.lightBg,
  onSurface: Color(0xFF14253B),
  onSurfaceVariant: AppColors.lightTextSecondary,
  surfaceDim: Color(0xFFE3EBF2),
  surfaceBright: Colors.white,
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Colors.white,
  surfaceContainer: Color(0xFFEDF3F8),
  surfaceContainerHigh: Color(0xFFE6EEF5),
  surfaceContainerHighest: Color(0xFFDFE9F1),
  outline: Color(0xFF7A90A6),
  outlineVariant: AppColors.lightOutline,
  shadow: Colors.black,
  scrim: Colors.black,
  inverseSurface: AppColors.navy,
  onInverseSurface: AppColors.darkText,
  inversePrimary: AppColors.sky,
  surfaceTint: Colors.transparent,
);

const ColorScheme darkScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: AppColors.sky,
  onPrimary: Color(0xFF06203A),
  primaryContainer: AppColors.navy,
  onPrimaryContainer: Color(0xFFCFEFFA),
  secondary: AppColors.aqua,
  onSecondary: Color(0xFF06203A),
  secondaryContainer: Color(0xFF1F4A73),
  onSecondaryContainer: AppColors.aquaSoft,
  tertiary: Color(0xFF8FB8E0),
  onTertiary: AppColors.darkBg,
  tertiaryContainer: Color(0xFF244468),
  onTertiaryContainer: Color(0xFFD6E6F7),
  error: Color(0xFFFB7185),
  onError: Color(0xFF3B0A16),
  errorContainer: Color(0xFF4A1626),
  onErrorContainer: Color(0xFFFFD9DF),
  surface: AppColors.darkBg,
  onSurface: AppColors.darkText,
  onSurfaceVariant: Color(0xFF9FB3C8),
  surfaceDim: Color(0xFF070F1D),
  surfaceBright: Color(0xFF22344F),
  surfaceContainerLowest: Color(0xFF070F1D),
  surfaceContainerLow: AppColors.darkSurface,
  surfaceContainer: Color(0xFF101C32),
  surfaceContainerHigh: AppColors.darkContainer,
  surfaceContainerHighest: Color(0xFF22344F),
  outline: Color(0xFF5F7794),
  outlineVariant: AppColors.darkOutline,
  shadow: Colors.black,
  scrim: Colors.black,
  inverseSurface: AppColors.darkText,
  onInverseSurface: AppColors.darkBg,
  inversePrimary: AppColors.blue,
  surfaceTint: Colors.transparent,
);

/// Status-bar / navigation-bar icons that contrast with the app background: dark icons on the light theme,
/// light icons on the dark one (the bars themselves are transparent, edge to edge).
SystemUiOverlayStyle systemBarsFor(Brightness b) =>
    (b == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark)
        .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
        );

ThemeData buildTheme(Brightness brightness) {
  final scheme = brightness == Brightness.dark ? darkScheme : lightScheme;
  final shape16 = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );
  return ThemeData(
    fontFamily: kAppFont,
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    dividerColor: scheme.outlineVariant,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: systemBarsFor(brightness),
      titleTextStyle: TextStyle(
        fontFamily: kAppFont,
        fontSize: 24,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: scheme.onSurface,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: TextStyle(
        fontFamily: kAppFont,
        color: scheme.onInverseSurface,
      ),
      actionTextColor: scheme.inversePrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: kAppFont,
          fontSize: 11,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: shape16,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: scheme.primary),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.primary,
        side: BorderSide(color: scheme.outlineVariant),
        shape: shape16,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      selectedColor: scheme.primaryContainer,
      side: BorderSide(color: scheme.outlineVariant),
      labelStyle: TextStyle(
        fontFamily: kAppFont,
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: kAppFont,
        color: scheme.onPrimaryContainer,
        fontWeight: FontWeight.w700,
      ),
      checkmarkColor: scheme.primary,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.primaryContainer
              : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.onPrimaryContainer
              : scheme.onSurfaceVariant,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
      ),
    ),
    // One corner radius (28) for every surface that floats over the app: dialogs, pickers, bottom sheets.
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      titleTextStyle: TextStyle(
        fontFamily: kAppFont,
        fontSize: 22,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.2,
        color: scheme.onSurface,
      ),
      contentTextStyle: TextStyle(
        fontFamily: kAppFont,
        fontSize: 14.5,
        height: 1.45,
        color: scheme.onSurfaceVariant,
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      headerBackgroundColor: scheme.primary,
      headerForegroundColor: scheme.onPrimary,
      dayForegroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.onPrimary
            : s.contains(WidgetState.disabled)
            ? scheme.onSurface.withValues(alpha: 0.38)
            : scheme.onSurface,
      ),
      dayBackgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.primary : null,
      ),
      todayForegroundColor: WidgetStatePropertyAll(scheme.primary),
      todayBorder: BorderSide(color: scheme.primary),
      yearForegroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.onPrimary
            : scheme.onSurface,
      ),
      yearBackgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.primary : null,
      ),
      cancelButtonStyle: TextButton.styleFrom(
        foregroundColor: scheme.onSurfaceVariant,
      ),
      confirmButtonStyle: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        // a button textStyle replaces the theme's font, so name it again
        textStyle: const TextStyle(
          fontFamily: kAppFont,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      hourMinuteShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      hourMinuteColor: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest,
      ),
      hourMinuteTextColor: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.onPrimaryContainer
            : scheme.onSurface,
      ),
      dayPeriodShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      dayPeriodColor: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.primaryContainer
            : Colors.transparent,
      ),
      dayPeriodTextColor: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.onPrimaryContainer
            : scheme.onSurfaceVariant,
      ),
      dialBackgroundColor: scheme.surfaceContainerHighest,
      dialHandColor: scheme.primary,
      dialTextColor: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.onPrimary
            : scheme.onSurface,
      ),
      entryModeIconColor: scheme.primary,
      cancelButtonStyle: TextButton.styleFrom(
        foregroundColor: scheme.onSurfaceVariant,
      ),
      confirmButtonStyle: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        // a button textStyle replaces the theme's font, so name it again
        textStyle: const TextStyle(
          fontFamily: kAppFont,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: scheme.surfaceContainerLow,
      showDragHandle: true,
      dragHandleColor: scheme.outlineVariant,
      dragHandleSize: const Size(40, 4),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      modalBarrierColor: Colors.black.withValues(alpha: 0.5),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.primaryContainer,
      circularTrackColor: Colors.transparent,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.onPrimary
            : scheme.outline,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.surfaceContainerHighest,
      ),
    ),
  );
}

InputDecoration fieldDecoration(
  BuildContext context,
  String label, {
  String? error,
  IconData? icon,
  String? hint,
}) {
  final scheme = Theme.of(context).colorScheme;
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: error,
    prefixIcon: icon == null ? null : Icon(icon),
    filled: true,
    // a visible edge (3:1) so the field reads as a field, not as text on the page
    fillColor: scheme.brightness == Brightness.dark
        ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
        : scheme.surfaceContainerLowest,
    border: border(scheme.outline),
    enabledBorder: border(scheme.outline),
    focusedBorder: border(scheme.primary, 1.6),
    errorBorder: border(scheme.error),
    focusedErrorBorder: border(scheme.error, 1.6),
  );
}

import 'package:material_ui/material_ui.dart';

import 'azadi_colors.dart';
import 'azadi_typography.dart';

/// Builds locked Dark-First (Midnight Lapis) and Light (Joshaghan Marble)
/// themes enforcing the 60-30-10 color balance and WCAG 2.1 AAA CTA contrast.
abstract final class AzadiTheme {
  static ThemeData build({
    required Brightness brightness,
    required Locale locale,
  }) {
    final isDark = brightness == Brightness.dark;
    final palette =
        isDark ? AzadiPaletteExtension.dark : AzadiPaletteExtension.light;

    final colorScheme = isDark
        ? const ColorScheme.dark(
            primary: AzadiColors.primary400,
            onPrimary: AzadiColors.navy950,
            secondary: AzadiColors.primary300,
            onSecondary: AzadiColors.navy950,
            surface: AzadiColors.navy800,
            onSurface: AzadiColors.marble100,
            surfaceContainerHighest: AzadiColors.navy700,
            onSurfaceVariant: AzadiColors.textLightSub,
            outline: AzadiColors.navy600,
            error: AzadiColors.statusError,
            onError: AzadiColors.marble50,
          )
        : const ColorScheme.light(
            primary: AzadiColors.primary600,
            onPrimary: AzadiColors.marble50,
            secondary: AzadiColors.primary500,
            onSecondary: AzadiColors.marble50,
            surface: AzadiColors.marble50,
            onSurface: AzadiColors.navy900,
            surfaceContainerHighest: AzadiColors.marble200,
            onSurfaceVariant: AzadiColors.textDarkSub,
            outline: AzadiColors.marble300,
            error: AzadiColors.statusError,
            onError: AzadiColors.marble50,
          );

    final textTheme = AzadiTypography.buildTextTheme(
      locale: locale,
      primaryTextColor: palette.textMain,
      secondaryTextColor: palette.textSub,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: palette.canvas,
      cardColor: palette.cardSurface,
      dividerColor: palette.borderStrong,
      splashFactory: NoSplash.splashFactory,
      hoverColor: Colors.transparent,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      focusColor: Colors.transparent,
      fontFamily: AzadiTypography.primaryFamilyFor(locale),
      fontFamilyFallback: AzadiTypography.fallbackFor(locale),
      textTheme: textTheme,
      extensions: [palette],
      appBarTheme: AppBarTheme(
        backgroundColor: palette.canvas,
        foregroundColor: palette.textMain,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: palette.cardSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: palette.borderStrong),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.ctaBackground,
          foregroundColor: palette.onCta,
          textStyle: AzadiTypography.styleFor(
            locale,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.textMain,
          side: BorderSide(color: palette.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ).copyWith(
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return palette.activeTint;
            }
            if (states.contains(WidgetState.hovered)) {
              return palette.softHover;
            }
            return palette.softHoverRest;
          }),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return palette.onCta;
          }
          return palette.textSub;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return palette.ctaBackground;
          }
          return palette.cardHover;
        }),
        trackOutlineColor: WidgetStateProperty.all(palette.borderStrong),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.cardSurface,
        indicatorColor: palette.activeTint,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return AzadiTypography.styleFor(
            locale,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? palette.iconActive : palette.iconDefault,
            height: 1.3,
          );
        }),
      ),
    );
  }
}

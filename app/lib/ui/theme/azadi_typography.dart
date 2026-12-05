import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/asset_paths.dart';

/// Dynamically registers bundled commercial `IRANYekan` weights when present
/// locally/in private CI, while never failing public open-source builds where
/// `assets/fonts/iranyekan/*.ttf` are excluded by `.gitignore`.
abstract final class AzadiFontLoader {
  static bool _loaded = false;
  static bool _hasIranYekan = false;
  static int _loadedWeightsCount = 0;

  static bool get hasIranYekan => _hasIranYekan;
  static int get loadedWeightsCount => _loadedWeightsCount;

  static Future<void> loadIfPresent({AssetBundle? bundle}) async {
    if (_loaded) return;
    _loaded = true;

    final targetBundle = bundle ?? rootBundle;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(targetBundle);
      final ttfKeys = manifest
          .listAssets()
          .where(
            (key) =>
                key.startsWith(AssetPaths.iranYekanPrefix) &&
                key.toLowerCase().endsWith('.ttf'),
          )
          .toList()
        ..sort();

      if (ttfKeys.isEmpty) {
        _hasIranYekan = false;
        _loadedWeightsCount = 0;
        return;
      }

      final loader = FontLoader('IRANYekan');
      for (final key in ttfKeys) {
        loader.addFont(targetBundle.load(key));
      }
      await loader.load();
      _hasIranYekan = true;
      _loadedWeightsCount = ttfKeys.length;
    } on FlutterError {
      _hasIranYekan = false;
      _loadedWeightsCount = 0;
    }
  }

  @visibleForTesting
  static void resetForTesting() {
    _loaded = false;
    _hasIranYekan = false;
    _loadedWeightsCount = 0;
  }
}

/// Locale-aware typography helpers per `docs/02-visual-identity.md` Section 6.
abstract final class AzadiTypography {
  static const String latinFamily = 'Inter';
  static const String persianFamily = 'IRANYekan';
  static const String persianFallbackFamily = 'Vazirmatn';

  static String primaryFamilyFor(Locale locale) {
    return locale.languageCode == 'fa' ? persianFamily : latinFamily;
  }

  static List<String> fallbackFor(Locale locale) {
    return locale.languageCode == 'fa'
        ? const [persianFallbackFamily, latinFamily, 'sans-serif']
        : const [persianFallbackFamily, 'sans-serif'];
  }

  static double bodyLineHeightFor(Locale locale) {
    return locale.languageCode == 'fa' ? 1.70 : 1.45;
  }

  /// Creates a [TextStyle] calibrated for [locale], applying variable weight axes
  /// for `Inter` and clean static weights for `IRANYekan` / `Vazirmatn`.
  static TextStyle styleFor(
    Locale locale, {
    required double fontSize,
    FontWeight fontWeight = FontWeight.w400,
    Color? color,
    double? height,
  }) {
    final isFa = locale.languageCode == 'fa';
    return TextStyle(
      fontFamily: primaryFamilyFor(locale),
      fontFamilyFallback: fallbackFor(locale),
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontVariations: isFa
          ? null
          : <FontVariation>[
              FontVariation.weight(fontWeight.value.toDouble()),
            ],
      height: height ?? bodyLineHeightFor(locale),
      color: color,
    );
  }

  /// Monospace `tabular-nums` style for live session timers and latency metrics,
  /// preserving complete Persian/Arabic numeral and script fallbacks so FA
  /// values (`۰-۹`) never render as missing-glyph tofu boxes.
  static TextStyle tabularMetricsStyle({
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: 'JetBrains Mono',
      fontFamilyFallback: const [
        latinFamily,
        persianFamily,
        persianFallbackFamily,
        'Segoe UI',
        'Tahoma',
        'Consolas',
        'Courier New',
        'monospace',
      ],
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: color,
    );
  }

  /// Tabular `00:00:00` / `۰۰:۰۰:۰۰` session timer style using `Vazirmatn`
  /// with `FontFeature.tabularFigures()` in Persian (`isFa`) so digits never
  /// jitter horizontally as seconds tick.
  static TextStyle sessionTimerStyle({
    required bool isFa,
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
  }) {
    if (!isFa) {
      return tabularMetricsStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
      );
    }
    return TextStyle(
      fontFamily: persianFallbackFamily,
      fontFamilyFallback: const [
        persianFamily,
        latinFamily,
        'sans-serif',
      ],
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: color,
    );
  }

  static TextTheme buildTextTheme({
    required Locale locale,
    required Color primaryTextColor,
    required Color secondaryTextColor,
  }) {
    final isFa = locale.languageCode == 'fa';
    final headingHeight = isFa ? 1.45 : 1.25;
    final bodyHeight = bodyLineHeightFor(locale);

    return TextTheme(
      headlineMedium: styleFor(
        locale,
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: primaryTextColor,
        height: headingHeight,
      ),
      titleLarge: styleFor(
        locale,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: primaryTextColor,
        height: headingHeight,
      ),
      titleMedium: styleFor(
        locale,
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: primaryTextColor,
        height: bodyHeight,
      ),
      titleSmall: styleFor(
        locale,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: primaryTextColor,
        height: bodyHeight,
      ),
      bodyLarge: styleFor(
        locale,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: primaryTextColor,
        height: bodyHeight,
      ),
      bodyMedium: styleFor(
        locale,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: secondaryTextColor,
        height: bodyHeight,
      ),
      bodySmall: styleFor(
        locale,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: secondaryTextColor,
        height: bodyHeight,
      ),
      labelLarge: styleFor(
        locale,
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: primaryTextColor,
        height: 1.3,
      ),
      labelMedium: styleFor(
        locale,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: secondaryTextColor,
        height: 1.3,
      ),
    );
  }
}

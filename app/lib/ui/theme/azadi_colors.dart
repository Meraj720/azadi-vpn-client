import 'package:material_ui/material_ui.dart';

/// Locked Azadi VPN brand color palette and gradients extracted verbatim from
/// `assets/azadi-color-studio.html` and `docs/02-visual-identity.md`.
abstract final class AzadiColors {
  // Primary — Persian Turquoise
  static const Color primary50 = Color(0xFFF0FDFA);
  static const Color primary100 = Color(0xFFECFEFF);
  static const Color primary200 = Color(0xFF5EEAD4);
  static const Color primary300 = Color(0xFF2DD4BF);
  static const Color primary400 = Color(0xFF14B8A6);
  static const Color primary500 = Color(0xFF0D9488);
  static const Color primary600 = Color(0xFF0F766E);
  static const Color primary700 = Color(0xFF0B5F66);
  static const Color primary800 = Color(0xFF084C49);
  static const Color primary900 = Color(0xFF07444E);

  // Secondary — Midnight Lapis Navy
  static const Color navy950 = Color(0xFF060A15);
  static const Color navy900 = Color(0xFF090E1C);
  static const Color navy800 = Color(0xFF111C35);
  static const Color navy700 = Color(0xFF1A294B);
  static const Color navy600 = Color(0xFF263B66);
  static const Color navy500 = Color(0xFF334E82);

  // Monument Neutral — Joshaghan Marble
  static const Color marble50 = Color(0xFFFFFFFF);
  static const Color marble100 = Color(0xFFFCF9F4);
  static const Color marble200 = Color(0xFFF2EAE0);
  static const Color marble300 = Color(0xFFE6DDD0);
  static const Color marble400 = Color(0xFFC8BAA6);
  static const Color marble500 = Color(0xFF9E8E78);

  // UI Neutrals & Semantic VPN Status
  static const Color textLightSub = Color(0xFF94A3B8);
  static const Color textDarkSub = Color(0xFF475569);
  static const Color textMuted = Color(0xFF64748B);

  static const Color statusConnected = Color(0xFF10B981);
  static const Color statusConnecting = Color(0xFFF59E0B);
  static const Color statusError = Color(0xFFEF4444);
  static const Color statusInfo = Color(0xFF38BDF8);

  // Six-Step Tunnel Depth Scale
  static const Color tunnel1 = Color(0xFF07444E);
  static const Color tunnel2 = Color(0xFF0A616A);
  static const Color tunnel3 = Color(0xFF0D7B7D);
  static const Color tunnel4 = Color(0xFF129A94);
  static const Color tunnel5 = Color(0xFF34D3C2);
  static const Color tunnel6 = Color(0xFFECFEFF);

  static const List<Color> tunnelDepthScale = [
    tunnel1,
    tunnel2,
    tunnel3,
    tunnel4,
    tunnel5,
    tunnel6,
  ];

  // Official Brand Gradients
  static const LinearGradient heroSkyGradient = LinearGradient(
    begin: Alignment(-0.76, -1.0),
    end: Alignment(0.76, 1.0),
    stops: [0.0, 0.5, 1.0],
    colors: [navy900, navy800, navy700],
  );

  static const RadialGradient ambientPortalGlow = RadialGradient(
    center: Alignment(0.0, 0.36),
    radius: 0.72,
    stops: [0.0, 0.55, 1.0],
    colors: [
      Color(0x610F766E), // rgba(15, 118, 110, 0.38)
      Color(0x241E3A8A), // rgba(30, 58, 138, 0.14)
      Color(0x00090E1C), // rgba(9, 14, 28, 0)
    ],
  );

  static const LinearGradient primaryCtaDark = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.55, 1.0],
    colors: [primary300, primary400, primary500],
  );

  static const LinearGradient primaryCtaLight = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.55, 1.0],
    colors: [primary500, primary600, primary700],
  );

  static const LinearGradient joshaghanMarbleGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0.0, 0.52, 1.0],
    colors: [marble50, marble100, marble200],
  );

  static const LinearGradient shadedMarbleWingGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0.0, 1.0],
    colors: [marble300, marble400],
  );
}

/// Theme-resolved semantic palette enforcing the 60-30-10 rule and WCAG 2.1 AAA
/// contrast pairs for both Dark-First (Midnight Lapis) and Light (Marble) UI.
@immutable
class AzadiPaletteExtension extends ThemeExtension<AzadiPaletteExtension> {
  const AzadiPaletteExtension({
    required this.isDark,
    required this.canvasDeep,
    required this.canvas,
    required this.cardSurface,
    required this.cardHover,
    required this.borderSubtle,
    required this.borderStrong,
    required this.textMain,
    required this.textSub,
    required this.textMuted,
    required this.accent,
    required this.ctaBackground,
    required this.ctaPressed,
    required this.onCta,
    required this.iconDefault,
    required this.iconHover,
    required this.iconActive,
    required this.iconPressed,
    required this.iconDisabled,
    required this.iconOnCta,
    required this.activeTint,
    required this.activeBorder,
    required this.ctaGradient,
  });

  final bool isDark;
  final Color canvasDeep;
  final Color canvas;
  final Color cardSurface;
  final Color cardHover;
  final Color borderSubtle;
  final Color borderStrong;
  final Color textMain;
  final Color textSub;
  final Color textMuted;
  final Color accent;
  final Color ctaBackground;
  final Color ctaPressed;
  final Color onCta;
  final Color iconDefault;
  final Color iconHover;
  final Color iconActive;
  final Color iconPressed;
  final Color iconDisabled;
  final Color iconOnCta;
  final Color activeTint;
  final Color activeBorder;
  final LinearGradient ctaGradient;

  /// Soft Stitch hover surface (`#1A294B` @ 55% Dark, `#F2EAE0` @ 65% Light)
  /// preventing harsh grey Material ink flashes on white `#FFFFFF` Light cards.
  Color get softHover => isDark
      ? const Color(0xFF1A294B).withValues(alpha: 0.55)
      : const Color(0xFFF2EAE0).withValues(alpha: 0.65);

  /// Zero-alpha rest tint matching [softHover]'s RGB channels so Flutter's
  /// non-premultiplied `Color.lerp` never dips through black/muddy grey
  /// (`Colors.transparent` = `0x00000000`) on Light-theme hover fades.
  Color get softHoverRest => softHover.withValues(alpha: 0.0);

  /// 100%-opaque hover surface for elements resting on [cardSurface].
  Color get cardSurfaceHover => Color.alphaBlend(softHover, cardSurface);

  /// 100%-opaque hover surface for elements resting on [canvas].
  Color get canvasHover => Color.alphaBlend(softHover, canvas);

  /// 100%-opaque active card fill (`activeTint` pre-composited over [canvas])
  /// so Flutter's non-premultiplied `Color.lerp` in `AnimatedContainer`
  /// transitions smoothly without a bright/dark teal alpha-spike flash when
  /// switching between selected and unselected cards.
  Color get activeCardSurface => Color.alphaBlend(activeTint, canvas);

  /// 100%-opaque active card border (`activeBorder` pre-composited over
  /// [canvas]) avoiding non-premultiplied alpha spikes during card deselection.
  Color get activeCardBorder => Color.alphaBlend(activeBorder, canvas);

  static const AzadiPaletteExtension dark = AzadiPaletteExtension(
    isDark: true,
    canvasDeep: AzadiColors.navy950,
    canvas: AzadiColors.navy900,
    cardSurface: AzadiColors.navy800,
    cardHover: AzadiColors.navy700,
    borderSubtle: Color(0x14FFFFFF), // rgba(255, 255, 255, 0.08) Stitch hairline
    borderStrong: AzadiColors.navy600,
    textMain: AzadiColors.marble100,
    textSub: AzadiColors.textLightSub,
    textMuted: AzadiColors.textMuted,
    accent: AzadiColors.primary300,
    ctaBackground: AzadiColors.primary400,
    ctaPressed: AzadiColors.primary500,
    onCta: AzadiColors.navy950,
    iconDefault: AzadiColors.textLightSub,
    iconHover: AzadiColors.marble100,
    iconActive: AzadiColors.primary300,
    iconPressed: AzadiColors.primary400,
    iconDisabled: AzadiColors.navy500,
    iconOnCta: AzadiColors.navy950,
    activeTint: Color(0x242DD4BF), // rgba(45, 212, 191, 0.14)
    activeBorder: Color(0x4D2DD4BF), // rgba(45, 212, 191, 0.30)
    ctaGradient: AzadiColors.primaryCtaDark,
  );

  static const AzadiPaletteExtension light = AzadiPaletteExtension(
    isDark: false,
    canvasDeep: AzadiColors.marble200,
    canvas: AzadiColors.marble100,
    cardSurface: AzadiColors.marble50,
    cardHover: AzadiColors.marble100,
    borderSubtle: Color(0x14090E1C), // rgba(9, 14, 28, 0.08) subtle marble hairline
    borderStrong: AzadiColors.marble300,
    textMain: AzadiColors.navy900,
    textSub: AzadiColors.textDarkSub,
    textMuted: AzadiColors.textMuted,
    accent: AzadiColors.primary600,
    ctaBackground: AzadiColors.primary600,
    ctaPressed: AzadiColors.primary700,
    onCta: AzadiColors.marble50,
    iconDefault: AzadiColors.textDarkSub,
    iconHover: AzadiColors.navy900,
    iconActive: AzadiColors.primary600,
    iconPressed: AzadiColors.primary700,
    iconDisabled: AzadiColors.marble500,
    iconOnCta: AzadiColors.marble50,
    activeTint: Color(0x1A0D9488), // rgba(13, 148, 136, 0.10)
    activeBorder: Color(0x520F766E), // rgba(15, 118, 110, 0.32)
    ctaGradient: AzadiColors.primaryCtaLight,
  );

  @override
  AzadiPaletteExtension copyWith({
    bool? isDark,
    Color? canvasDeep,
    Color? canvas,
    Color? cardSurface,
    Color? cardHover,
    Color? borderSubtle,
    Color? borderStrong,
    Color? textMain,
    Color? textSub,
    Color? textMuted,
    Color? accent,
    Color? ctaBackground,
    Color? ctaPressed,
    Color? onCta,
    Color? iconDefault,
    Color? iconHover,
    Color? iconActive,
    Color? iconPressed,
    Color? iconDisabled,
    Color? iconOnCta,
    Color? activeTint,
    Color? activeBorder,
    LinearGradient? ctaGradient,
  }) {
    return AzadiPaletteExtension(
      isDark: isDark ?? this.isDark,
      canvasDeep: canvasDeep ?? this.canvasDeep,
      canvas: canvas ?? this.canvas,
      cardSurface: cardSurface ?? this.cardSurface,
      cardHover: cardHover ?? this.cardHover,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      textMain: textMain ?? this.textMain,
      textSub: textSub ?? this.textSub,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      ctaBackground: ctaBackground ?? this.ctaBackground,
      ctaPressed: ctaPressed ?? this.ctaPressed,
      onCta: onCta ?? this.onCta,
      iconDefault: iconDefault ?? this.iconDefault,
      iconHover: iconHover ?? this.iconHover,
      iconActive: iconActive ?? this.iconActive,
      iconPressed: iconPressed ?? this.iconPressed,
      iconDisabled: iconDisabled ?? this.iconDisabled,
      iconOnCta: iconOnCta ?? this.iconOnCta,
      activeTint: activeTint ?? this.activeTint,
      activeBorder: activeBorder ?? this.activeBorder,
      ctaGradient: ctaGradient ?? this.ctaGradient,
    );
  }

  @override
  AzadiPaletteExtension lerp(
    covariant ThemeExtension<AzadiPaletteExtension>? other,
    double t,
  ) {
    if (other is! AzadiPaletteExtension) return this;
    return AzadiPaletteExtension(
      isDark: t < 0.5 ? isDark : other.isDark,
      canvasDeep: Color.lerp(canvasDeep, other.canvasDeep, t)!,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      cardHover: Color.lerp(cardHover, other.cardHover, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textMain: Color.lerp(textMain, other.textMain, t)!,
      textSub: Color.lerp(textSub, other.textSub, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      ctaBackground: Color.lerp(ctaBackground, other.ctaBackground, t)!,
      ctaPressed: Color.lerp(ctaPressed, other.ctaPressed, t)!,
      onCta: Color.lerp(onCta, other.onCta, t)!,
      iconDefault: Color.lerp(iconDefault, other.iconDefault, t)!,
      iconHover: Color.lerp(iconHover, other.iconHover, t)!,
      iconActive: Color.lerp(iconActive, other.iconActive, t)!,
      iconPressed: Color.lerp(iconPressed, other.iconPressed, t)!,
      iconDisabled: Color.lerp(iconDisabled, other.iconDisabled, t)!,
      iconOnCta: Color.lerp(iconOnCta, other.iconOnCta, t)!,
      activeTint: Color.lerp(activeTint, other.activeTint, t)!,
      activeBorder: Color.lerp(activeBorder, other.activeBorder, t)!,
      ctaGradient: t < 0.5 ? ctaGradient : other.ctaGradient,
    );
  }
}

extension AzadiPaletteContext on BuildContext {
  AzadiPaletteExtension get azadiColors =>
      Theme.of(this).extension<AzadiPaletteExtension>() ??
      AzadiPaletteExtension.dark;
}

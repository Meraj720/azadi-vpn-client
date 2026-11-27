import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/azadi_colors.dart';
import 'azadi_icons.dart';

/// Semantic states matching the locked icon color matrix in `docs/02-visual-identity.md`.
enum AzadiIconState {
  inactive,
  hover,
  active,
  pressed,
  onCta,
  disabled,
}

/// Renders one of the 48 locked Pure Technical Monoline icons with optical stroke
/// scaling and automatic RTL mirroring where specified.
class AzadiIcon extends StatelessWidget {
  const AzadiIcon(
    this.iconId, {
    super.key,
    this.size = 24,
    this.state = AzadiIconState.inactive,
    this.color,
    this.semanticLabel,
  });

  final AzadiIconId iconId;
  final double size;
  final AzadiIconState state;
  final Color? color;
  final String? semanticLabel;

  /// Locked optical stroke rule from `assets/azadi-icon-kit.html`:
  /// - `<= 16px`: `2.0px`
  /// - `20px–24px`: `1.75px` (`2.0px` when active/pressed)
  /// - `>= 32px`: `1.5px` (`1.75px` when active/pressed)
  static double opticalStrokeWidth(double sizePx, {required bool isBoosted}) {
    if (sizePx <= 16) return 2.0;
    if (sizePx >= 32) return isBoosted ? 1.75 : 1.5;
    return isBoosted ? 2.0 : 1.75;
  }

  /// Builds the exact SVG string for [spec], exposed for unit tests and inspection.
  static String buildSvgString(
    AzadiIconSpec spec, {
    required double size,
    required bool isBoosted,
    required String strokeHex,
  }) {
    final sw = opticalStrokeWidth(size, isBoosted: isBoosted);
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
        'width="$size" height="$size" fill="none" stroke="$strokeHex" '
        'stroke-width="$sw" stroke-linecap="round" stroke-linejoin="round">'
        '${spec.svgBody}</svg>';
  }

  @override
  Widget build(BuildContext context) {
    final spec = AzadiIcons.byId(iconId);
    final palette = context.azadiColors;
    final resolvedColor = color ?? _colorForState(palette, state);
    final isBoosted =
        state == AzadiIconState.active || state == AzadiIconState.pressed;

    final hex =
        '#${(resolvedColor.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

    Widget icon = SvgPicture.string(
      buildSvgString(
        spec,
        size: size,
        isBoosted: isBoosted,
        strokeHex: hex,
      ),
      width: size,
      height: size,
      semanticsLabel: semanticLabel ?? spec.labelEn,
    );

    final isRtl = Directionality.of(context) == TextDirection.rtl;
    if (spec.rtlMirror && isRtl) {
      icon = Transform.flip(
        flipX: true,
        child: icon,
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Center(child: icon),
    );
  }

  static Color _colorForState(
    AzadiPaletteExtension palette,
    AzadiIconState state,
  ) {
    return switch (state) {
      AzadiIconState.inactive => palette.iconDefault,
      AzadiIconState.hover => palette.iconHover,
      AzadiIconState.active => palette.iconActive,
      AzadiIconState.pressed => palette.iconPressed,
      AzadiIconState.onCta => palette.iconOnCta,
      AzadiIconState.disabled => palette.iconDisabled,
    };
  }
}

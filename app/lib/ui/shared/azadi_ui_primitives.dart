import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/telemetry/live_traffic_monitor.dart';
import '../../core/vpn/stage1_relays.dart';
import '../../core/vpn/vpn_routing_options.dart';
import '../../core/vpn/vpn_state.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';
import '../theme/azadi_typography.dart';
import 'azadi_formatters.dart';
import 'country_flag_icon.dart';

/// Reusable pointer-hover & click-cursor wrapper for desktop Stitch states
/// (`150ms` smooth transitions + `SystemMouseCursors.click`) without any
/// underlying Material/InkWell splash or grey hover layer.
class AzadiHoverRegion extends StatefulWidget {
  const AzadiHoverRegion({
    super.key,
    required this.builder,
    this.onTap,
    this.borderRadius,
  });

  final Widget Function(BuildContext context, bool hovered) builder;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;

  @override
  State<AzadiHoverRegion> createState() => _AzadiHoverRegionState();
}

class _AzadiHoverRegionState extends State<AzadiHoverRegion> {
  bool _hovered = false;

  @override
  void didUpdateWidget(covariant AzadiHoverRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && _hovered) {
      _hovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final child = widget.builder(context, _hovered && enabled);
    if (!enabled) return child;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: child,
      ),
    );
  }
}

/// Surface container card matching Stitch geometry (`16px` radius, hairline
/// outline, optional turquoise highlight border, and `150ms` pointer hover).
class AzadiSurfaceCard extends StatelessWidget {
  const AzadiSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.highlighted = false,
    this.borderRadius = 16,
    this.onTap,
    this.backgroundColor,
    this.borderColor,
    this.semanticLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool highlighted;
  final double borderRadius;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? borderColor;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final bg = backgroundColor ?? palette.cardSurface;
    final resolvedRestBorder = highlighted
        ? (borderColor ?? palette.activeCardBorder)
        : (borderColor ?? palette.borderSubtle);
    final radius = BorderRadius.circular(borderRadius);

    Widget buildCard(bool hovered) {
      final hoverBg = backgroundColor == null
          ? palette.cardSurfaceHover
          : Color.alphaBlend(palette.softHover, bg);
      final resolvedBg = hovered && !highlighted ? hoverBg : bg;
      final resolvedBorder = hovered && !highlighted
          ? Color.alphaBlend(
              palette.accent.withValues(alpha: 0.50),
              palette.canvas,
            )
          : resolvedRestBorder;

      return AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: resolvedBg,
          borderRadius: radius,
          border: Border.all(color: resolvedBorder, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      );
    }

    final inner = onTap != null
        ? AzadiHoverRegion(
            onTap: onTap,
            borderRadius: radius,
            builder: (context, hovered) => buildCard(hovered),
          )
        : buildCard(false);

    if (semanticLabel == null) return inner;
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: inner,
    );
  }
}

/// Pure technical monoline relay/network emblem matching Stage 1 networks
/// (`WARP`, `VLESS + Reality`, `Emergency`, `Auto`) using only [AzadiIcon].
class AzadiRelayEmblem extends StatelessWidget {
  const AzadiRelayEmblem({
    super.key,
    required this.countryCode,
    this.size = 36,
    this.active = false,
  });

  final String countryCode;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final showFlag = CountryFlagIcon.isSupportedCountry(countryCode);
    if (showFlag) {
      return CountryFlagIcon(
        countryCode: countryCode,
        size: size,
        borderRadius: 10,
      );
    }

    if (countryCode == 'turbo' || countryCode == 'warp') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: active
              ? palette.accent.withValues(alpha: 0.16)
              : palette.cardHover.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color:
                active ? palette.activeBorder : palette.borderSubtle,
          ),
        ),
        child: Center(
          child: AzadiWarpEmblemIcon(
            size: size * 0.56,
            color: active ? palette.accent : palette.iconDefault,
          ),
        ),
      );
    }

    final iconId = switch (countryCode.toLowerCase()) {
      'cf' => AzadiIconId.shieldProtected,
      'global' => AzadiIconId.serversGlobe,
      'rescue' => AzadiIconId.tunMode,
      _ => AzadiIconId.smartConnect,
    };
    final accent = switch (countryCode) {
      'rescue' => AzadiColors.statusConnecting,
      'global' => AzadiColors.statusInfo,
      _ => palette.accent,
    };

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: active
            ? accent.withValues(alpha: 0.16)
            : palette.cardHover.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active ? accent.withValues(alpha: 0.45) : palette.borderSubtle,
        ),
      ),
      child: Center(
        child: AzadiIcon(
          iconId,
          size: size * 0.52,
          color: active ? accent : palette.iconDefault,
        ),
      ),
    );
  }
}

/// Latency pill (`-- ms` neutral when unmeasured, or optical RTT capsule).
/// When [onTap] is provided (Connected state), renders an interactive
/// `MouseRegion` + `InkWell` capsule with an inline loading indicator while
/// [isRefreshing] is true, isolating taps from any parent card gesture.
class AzadiLatencyCapsule extends StatefulWidget {
  const AzadiLatencyCapsule({
    super.key,
    required this.pingMs,
    required this.isFa,
    this.onTap,
    this.isRefreshing = false,
  });

  final int? pingMs;
  final bool isFa;
  final VoidCallback? onTap;
  final bool isRefreshing;

  @override
  State<AzadiLatencyCapsule> createState() => _AzadiLatencyCapsuleState();
}

class _AzadiLatencyCapsuleState extends State<AzadiLatencyCapsule> {
  bool _hovered = false;

  @override
  void didUpdateWidget(covariant AzadiLatencyCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && _hovered) {
      _hovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final val = widget.pingMs;
    final interactive = widget.onTap != null;
    final Color fg;
    final Color bg;
    final Color borderColor;
    if (val == null) {
      fg = palette.textMuted;
      bg = palette.cardHover.withValues(alpha: palette.isDark ? 0.50 : 0.70);
      borderColor = palette.borderSubtle;
    } else {
      fg = AzadiFormatters.latencyColor(val, palette);
      final base = val <= 400
          ? AzadiColors.statusConnected
          : (val <= 800
              ? AzadiColors.statusConnecting
              : AzadiColors.statusError);
      bg = base.withValues(
        alpha: (_hovered && interactive)
            ? (palette.isDark ? 0.24 : 0.18)
            : (palette.isDark ? 0.14 : 0.10),
      );
      borderColor = base.withValues(
        alpha: (_hovered && interactive)
            ? 0.62
            : (palette.isDark ? 0.34 : 0.36),
      );
    }

    final pill = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      constraints: const BoxConstraints(minHeight: 28, minWidth: 68),
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: Center(
              child: widget.isRefreshing
                  ? SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: fg,
                      ),
                    )
                  : AzadiIcon(AzadiIconId.pingSignal, size: 14, color: fg),
            ),
          ),
          const SizedBox(width: 5),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 140),
            opacity: widget.isRefreshing ? 0.65 : 1.0,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                AzadiFormatters.formatPingMs(val, isFa: widget.isFa),
                style: AzadiTypography.tabularMetricsStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (!interactive) return pill;

    final tooltipLabel =
        widget.isFa ? 'به‌روزرسانی پینگ زنده' : 'Refresh live ping';
    return Tooltip(
      message: tooltipLabel,
      child: Semantics(
        button: true,
        label: tooltipLabel,
        child: MouseRegion(
          cursor: widget.isRefreshing
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          onEnter: (_) {
            if (!_hovered) setState(() => _hovered = true);
          },
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Keep a no-op handler while refreshing so rapid taps never
            // bubble through to the parent relay card (`onOpenServers`).
            onTap: widget.isRefreshing ? () {} : widget.onTap,
            child: pill,
          ),
        ),
      ),
    );
  }
}

/// Tactile Stitch pill switch supporting clean LTR/RTL thumb travel and
/// WCAG 2.1 AAA high-contrast checked state.
class AzadiSwitchPill extends StatelessWidget {
  const AzadiSwitchPill({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.compact = false,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String semanticLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final width = compact ? 36.0 : 44.0;
    final height = compact ? 20.0 : 24.0;
    final thumbSize = compact ? 12.0 : 16.0;

    final offTrackColor =
        palette.isDark ? AzadiColors.navy700 : AzadiColors.marble200;
    final offBorderColor =
        palette.isDark ? AzadiColors.navy500 : AzadiColors.marble400;
    final offThumbColor =
        palette.isDark ? palette.textSub : AzadiColors.marble50;

    return Semantics(
      toggled: value,
      label: semanticLabel,
      child: AzadiHoverRegion(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(999),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          width: width,
          height: height,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value ? palette.ctaBackground : offTrackColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: hovered
                  ? palette.accent.withValues(alpha: 0.55)
                  : (value ? palette.ctaBackground : offBorderColor),
            ),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: value
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: Container(
              width: thumbSize,
              height: thumbSize,
              decoration: BoxDecoration(
                color: value ? palette.onCta : offThumbColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stitch Donate button matching header pill (`amber/connecting` accent).
class AzadiDonatePillButton extends StatelessWidget {
  const AzadiDonatePillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final fg = palette.isDark
        ? AzadiColors.statusConnecting
        : const Color(0xFF92400E);
    final baseBg = AzadiColors.statusConnecting.withValues(
      alpha: palette.isDark ? 0.12 : 0.10,
    );
    final hoverBg = AzadiColors.statusConnecting.withValues(alpha: 0.20);
    final border = AzadiColors.statusConnecting.withValues(alpha: 0.34);

    return Tooltip(
      message: label,
      child: AzadiHoverRegion(
        onTap: onTap,
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: compact ? 40 : 32,
          width: compact ? 40 : null,
          padding: compact
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: hovered ? hoverBg : baseBg,
            borderRadius: BorderRadius.circular(compact ? 10 : 12),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AzadiIcon(
                AzadiIconId.donateHeart,
                size: compact ? 18 : 16,
                color: fg,
              ),
              if (!compact) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Live dual-trace area wave (`Download` emerald + `Upload` sky info) for
/// Desktop Telemetry Dock and miniature Mobile metric tiles.
class AzadiBandwidthChart extends StatelessWidget {
  const AzadiBandwidthChart({
    super.key,
    required this.samples,
    required this.connected,
    this.height = 84,
    this.showUpload = true,
  });

  final List<TrafficSample> samples;
  final bool connected;
  final double height;
  final bool showUpload;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Opacity(
        opacity: connected ? 1.0 : 0.42,
        child: CustomPaint(
          painter: _BandwidthChartPainter(
            samples: samples,
            connected: connected,
            showUpload: showUpload,
            downColor:
                palette.isDark ? AzadiColors.statusConnected : const Color(0xFF059669),
            upColor:
                palette.isDark ? AzadiColors.statusInfo : const Color(0xFF0284C7),
            baselineColor: palette.borderStrong,
          ),
        ),
      ),
    );
  }
}

class _BandwidthChartPainter extends CustomPainter {
  _BandwidthChartPainter({
    required this.samples,
    required this.connected,
    required this.showUpload,
    required this.downColor,
    required this.upColor,
    required this.baselineColor,
  });

  final List<TrafficSample> samples;
  final bool connected;
  final bool showUpload;
  final Color downColor;
  final Color upColor;
  final Color baselineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final gridPaint = Paint()
      ..color = baselineColor.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (final ratio in const <double>[0.26, 0.57, 0.86]) {
      final y = size.height * ratio;
      for (double x = 0; x < size.width; x += 8) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 4, size.width), y),
          gridPaint,
        );
      }
    }

    if (!connected || samples.length < 2) {
      final idleValues = const <double>[
        0.10,
        0.13,
        0.11,
        0.15,
        0.12,
        0.16,
        0.13,
        0.17,
      ];
      _drawSeries(
        canvas,
        size,
        values: idleValues,
        peak: 1.0,
        color: downColor.withValues(alpha: 0.65),
        fillAlpha: 0.16,
      );
      return;
    }

    var peak = 64 * 1024.0;
    for (final s in samples) {
      peak = math.max(peak, math.max(s.downBytesPerSec, s.upBytesPerSec));
    }

    _drawSeries(
      canvas,
      size,
      values: samples.map((s) => s.downBytesPerSec).toList(growable: false),
      peak: peak,
      color: downColor,
      fillAlpha: 0.20,
    );
    if (showUpload) {
      _drawSeries(
        canvas,
        size,
        values: samples.map((s) => s.upBytesPerSec).toList(growable: false),
        peak: peak,
        color: upColor,
        fillAlpha: 0.12,
      );
    }
  }

  void _drawSeries(
    Canvas canvas,
    Size size, {
    required List<double> values,
    required double peak,
    required Color color,
    required double fillAlpha,
  }) {
    final points = <Offset>[];
    final count = values.length;
    for (var i = 0; i < count; i++) {
      final x = (i / (count - 1)) * size.width;
      final norm = (values[i] / peak).clamp(0.0, 1.0);
      final y = size.height - 6 - (norm * (size.height - 14));
      points.add(Offset(x, y));
    }

    final strokePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final cur = points[i];
      final midX = (prev.dx + cur.dx) / 2;
      strokePath.cubicTo(midX, prev.dy, midX, cur.dy, cur.dx, cur.dy);
    }

    final fillPath = Path.from(strokePath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: fillAlpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(strokePath, linePaint);
  }

  @override
  bool shouldRepaint(covariant _BandwidthChartPainter oldDelegate) {
    return oldDelegate.samples != samples ||
        oldDelegate.connected != connected ||
        oldDelegate.showUpload != showUpload ||
        oldDelegate.downColor != downColor;
  }
}

/// Segmented radio strip matching Desktop & Mobile Stitch controls cleanly and
/// preserving WCAG AAA contrast on active pill CTA backgrounds.
class AzadiSegmentedControl<T> extends StatelessWidget {
  const AzadiSegmentedControl({
    super.key,
    required this.options,
    required this.selectedValue,
    required this.onSelected,
    this.filledActive = true,
    this.height = 38,
    this.expanded = false,
  });

  final List<({T value, String label})> options;
  final T selectedValue;
  final ValueChanged<T> onSelected;
  final bool filledActive;
  final double height;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final control = Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: filledActive ? palette.canvas : palette.cardSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.borderStrong),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            _buildSegment(
              context,
              palette,
              options[i],
              expanded: expanded,
            ),
          ],
        ],
      ),
    );

    if (expanded) return control;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerEnd,
        child: control,
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context,
    AzadiPaletteExtension palette,
    ({T value, String label}) opt, {
    required bool expanded,
  }) {
    final isSelected = opt.value == selectedValue;
    final bgColor = !isSelected
        ? palette.softHoverRest
        : (filledActive ? palette.ctaBackground : palette.activeTint);
    final textColor = !isSelected
        ? palette.textSub
        : (filledActive ? palette.onCta : palette.accent);

    final item = AzadiHoverRegion(
      onTap: () => onSelected(opt.value),
      borderRadius: BorderRadius.circular(8),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        constraints: BoxConstraints(minWidth: expanded ? 0 : 62),
        padding: EdgeInsets.symmetric(horizontal: expanded ? 6 : 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: !isSelected && hovered ? palette.softHover : bgColor,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          opt.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: expanded ? 11.5 : 12,
            fontWeight: FontWeight.w700,
            color: !isSelected && hovered ? palette.textMain : textColor,
          ),
        ),
      ),
    );
    return expanded ? Expanded(child: item) : item;
  }
}

/// Shared active relay selector card used in Mobile Home, Desktop Home, and
/// Windows System Tray Popover.
class AzadiRelaySelectorCard extends StatelessWidget {
  const AzadiRelaySelectorCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.countryCode,
    required this.pingMs,
    required this.isFa,
    required this.onTap,
    this.onPingTap,
    this.isRefreshingPing = false,
    this.compact = false,
    this.expandedArrow,
    this.borderColor,
  });

  final String title;
  final String subtitle;
  final String countryCode;
  final int? pingMs;
  final bool isFa;
  final VoidCallback onTap;
  final VoidCallback? onPingTap;
  final bool isRefreshingPing;
  final bool compact;
  final bool? expandedArrow;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiSurfaceCard(
      onTap: onTap,
      borderColor: borderColor,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 14,
        vertical: compact ? 9 : 11,
      ),
      child: Row(
        children: [
          AzadiRelayEmblem(
            countryCode: countryCode,
            size: compact ? 32 : 38,
            active: true,
          ),
          SizedBox(width: compact ? 10 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 13 : 15,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 11.5 : 12.5,
                    color: palette.textSub,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AzadiLatencyCapsule(
            pingMs: pingMs,
            isFa: isFa,
            onTap: onPingTap,
            isRefreshing: isRefreshingPing,
          ),
          const SizedBox(width: 6),
          AzadiIcon(
            expandedArrow == null
                ? AzadiIconId.chevronForward
                : AzadiIconId.chevronDown,
            size: 16,
            state: AzadiIconState.inactive,
          ),
        ],
      ),
    );
  }
}

/// Sleek custom geometric WARP emblem (`docs/08` §6) separate from the locked
/// 48-icon `AzadiIconId` kit.
class AzadiWarpEmblemIcon extends StatelessWidget {
  const AzadiWarpEmblemIcon({
    super.key,
    this.size = 20,
    required this.color,
  });

  final double size;
  final Color color;

  static const String _svgPath =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M12.8 2.8L5.4 13.1h5.7l-1 8.1 8.5-10.7h-5.8l0-7.7z" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>'
      '<path d="M4.2 8.2A8.5 8.5 0 0 1 11 3.6" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/>'
      '<path d="M19.8 15.8A8.5 8.5 0 0 1 13 20.4" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/>'
      '</svg>';

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      _svgPath,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      semanticsLabel: 'WARP emblem',
    );
  }
}

/// Live translucent pill surfaced during WARP endpoint scanning (`scanningEndpoints`)
/// and quick reconnect (`quickReconnecting`) so cold-start sweeps feel responsive.
class AzadiWarpStatusPill extends StatelessWidget {
  const AzadiWarpStatusPill({
    super.key,
    required this.warpStage,
    required this.isFa,
    this.compact = false,
  });

  final WarpConnectionStage warpStage;
  final bool isFa;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (warpStage == WarpConnectionStage.none ||
        warpStage == WarpConnectionStage.connected) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFailed = warpStage == WarpConnectionStage.failed;
    final bgColor = isFailed
        ? AzadiColors.statusError.withValues(alpha: palette.isDark ? 0.16 : 0.10)
        : palette.activeTint;
    final borderColor = isFailed
        ? AzadiColors.statusError.withValues(alpha: 0.45)
        : palette.activeBorder;
    final fgColor = isFailed
        ? AzadiColors.statusError
        : (palette.isDark ? palette.accent : AzadiColors.primary700);

    final text = switch (warpStage) {
      WarpConnectionStage.scanningEndpoints => l10n.warpStageScanning,
      WarpConnectionStage.quickReconnecting => l10n.warpStageQuickReconnect,
      WarpConnectionStage.failed => isFa
          ? 'مسیر WARP ناموفق بود — بررسی جایگزین...'
          : 'WARP path failed — trying fallback...',
      WarpConnectionStage.connected || WarpConnectionStage.none => '',
    };

    return Container(
      key: const Key('warp_live_stage_pill'),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 4 : 5,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fgColor,
            ),
          ),
          const SizedBox(width: 7),
          AzadiWarpEmblemIcon(size: compact ? 13 : 14, color: fgColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 11.5 : 12,
                fontWeight: FontWeight.w700,
                color: fgColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Stitch v2 speedometer gauge icon (`Turbo` Free mode).
class AzadiTurboGaugeIcon extends StatelessWidget {
  const AzadiTurboGaugeIcon({
    super.key,
    this.size = 20,
    required this.color,
  });

  final double size;
  final Color color;

  static const String _svgPath =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M6 18.8A8.2 8.2 0 1 1 18 18.8" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"/>'
      '<circle cx="12" cy="13.8" r="1.6" stroke="currentColor" stroke-width="1.85"/>'
      '<path d="M13.1 12.7L16.4 9.4" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"/>'
      '</svg>';

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      _svgPath,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      semanticsLabel: 'Turbo gauge',
    );
  }
}

/// Returns the best measured real RTT across Stage 1 Turbo and Global modes,
/// or `null` when neither route has been probed yet.
int? bestSmartConnectPingMs(Map<String, int> pingsMs) {
  final candidates = <int>[
    if (pingsMs['aether_masque'] != null) pingsMs['aether_masque']!,
    if (pingsMs['aether_wg'] != null) pingsMs['aether_wg']!,
    if (pingsMs['global_reality'] != null) pingsMs['global_reality']!,
  ];
  if (candidates.isEmpty) return null;
  return candidates.reduce((a, b) => a < b ? a : b);
}

/// Resolves subtitle & country/emblem key for the currently active or selected Stage 1 relay.
({String title, String subtitle, String countryCode, int? pingMs})
    resolveActiveRelayDisplay({
  required String preferredRelayId,
  required List<Stage1RelayGroup> groups,
  required Map<String, int> pingsMs,
  required bool isFa,
  AzadiRouteMode? routeMode,
  bool isGlobalMode = false,
  int? liveLatencyMs,
  VpnConnectionStatus? vpnStatus,
  String? activeTransport,
}) {
  final effectiveMode = routeMode ??
      (isGlobalMode ? AzadiRouteMode.globalReality : AzadiRouteMode.autoDirect);

  Stage1RelayItem? matchTransportRelay(String transportLabel) {
    final normalized = transportLabel.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    String? targetId;
    if (normalized.contains('masque')) {
      targetId = 'aether_masque';
    } else if (normalized.contains('wireguard') || normalized.contains('wg')) {
      targetId = 'aether_wg';
    } else if (normalized.contains('reality') ||
        normalized.contains('vless') ||
        normalized.contains('cdn')) {
      targetId = 'global_reality';
    } else if (normalized.contains('emergency') ||
        normalized.contains('rescue')) {
      for (final g in groups) {
        if (g.category == Stage1RelayCategory.emergency &&
            g.relays.isNotEmpty) {
          return g.relays.first;
        }
      }
    }
    if (targetId == null) return null;
    for (final g in groups) {
      for (final r in g.relays) {
        if (r.id == targetId) return r;
      }
    }
    return null;
  }

  String? findGroupTitle(String groupId) {
    for (final g in groups) {
      if (g.id == groupId) {
        return isFa ? g.titleFa : g.titleEn;
      }
    }
    return null;
  }

  final isConnectedStatus = vpnStatus == VpnConnectionStatus.connected;
  final transport = activeTransport?.trim() ?? '';
  if ((isConnectedStatus || vpnStatus == VpnConnectionStatus.connecting) &&
      transport.isNotEmpty) {
    final isSmartSelected = preferredRelayId == 'auto' &&
        effectiveMode == AzadiRouteMode.smartConnect;
    if (transport.toLowerCase().contains('reality') ||
        transport.toLowerCase().contains('vless') ||
        transport.toLowerCase().contains('cdn')) {
      return (
        title: 'Global',
        subtitle: isSmartSelected
            ? (isFa ? 'اتصال هوشمند • $transport' : 'Smart Connect • $transport')
            : transport,
        countryCode: 'global',
        pingMs: isConnectedStatus
            ? liveLatencyMs
            : (liveLatencyMs ?? pingsMs['global_reality']),
      );
    }
    final liveRelay = matchTransportRelay(transport);
    if (liveRelay != null) {
      final groupTitle = findGroupTitle(liveRelay.groupId) ?? transport;
      final prefix = isSmartSelected
          ? (isFa ? 'اتصال هوشمند • ' : 'Smart Connect • ')
          : '';
      return (
        title: isFa ? liveRelay.titleFa : liveRelay.titleEn,
        subtitle: '$prefix$groupTitle',
        countryCode:
            isSmartSelected ? 'auto' : (liveRelay.id == 'aether_masque' ? 'turbo' : liveRelay.countryCode),
        pingMs: isConnectedStatus
            ? liveLatencyMs
            : (liveLatencyMs ?? pingsMs[liveRelay.id]),
      );
    }
    if (effectiveMode == AzadiRouteMode.globalReality || isGlobalMode) {
      return (
        title: 'Global',
        subtitle: transport,
        countryCode: 'global',
        pingMs: isConnectedStatus
            ? liveLatencyMs
            : (liveLatencyMs ?? pingsMs['global_reality']),
      );
    }
  }

  if (preferredRelayId == 'auto') {
    if (effectiveMode == AzadiRouteMode.globalReality || isGlobalMode) {
      return (
        title: 'Global',
        subtitle: 'sing-box • VLESS + XTLS-Vision + Reality',
        countryCode: 'global',
        pingMs: isConnectedStatus
            ? liveLatencyMs
            : (liveLatencyMs ?? pingsMs['global_reality']),
      );
    }
    final warpPing = isConnectedStatus
        ? liveLatencyMs
        : (liveLatencyMs ?? pingsMs['aether_masque'] ?? pingsMs['aether_wg']);
    if (effectiveMode == AzadiRouteMode.autoDirect) {
      return (
        title: 'Turbo',
        subtitle: isFa
            ? 'Aether MASQUE • حداکثر سرعت مستقیم'
            : 'Aether MASQUE Direct • Max Speed',
        countryCode: 'turbo',
        pingMs: warpPing,
      );
    }
    return (
      title: isFa ? 'اتصال هوشمند' : 'Smart Connect',
      subtitle: isFa
          ? 'تلاش خودکار Turbo و فال‌بک به Global'
          : 'Auto Turbo → Global fallback',
      countryCode: 'auto',
      pingMs: isConnectedStatus
          ? liveLatencyMs
          : (liveLatencyMs ?? bestSmartConnectPingMs(pingsMs)),
    );
  }

  for (final g in groups) {
    for (final r in g.relays) {
      if (r.id == preferredRelayId) {
        return (
          title: isFa ? r.titleFa : r.titleEn,
          subtitle: isFa ? g.titleFa : g.titleEn,
          countryCode: r.countryCode,
          pingMs: liveLatencyMs ?? pingsMs[r.id],
        );
      }
    }
  }

  return (
    title: isFa ? 'اتصال هوشمند' : 'Smart Connect',
    subtitle: isFa ? 'زنجیره چندلایه مرحله ۱' : 'Stage 1 Multi-Core Chain',
    countryCode: 'auto',
    pingMs: liveLatencyMs,
  );
}

/// Resolves Home screen & Tray relay card title/subtitle/countryCode for the active
/// Free Plan mode (`Smart Connect` / `Turbo` / `Global`) or Emergency Rescue node.
({String title, String subtitle, String countryCode, int? pingMs})
    resolveHomeRelayPresentation({
  required String preferredRelayId,
  required AzadiRouteMode routeMode,
  required List<Stage1RelayGroup> groups,
  required Map<String, int> pingsMs,
  required bool isFa,
  required AppLocalizations l10n,
  int? liveLatencyMs,
  required VpnConnectionStatus vpnStatus,
  String? activeTransport,
}) {
  final isEmergency = preferredRelayId.startsWith('emergency:');
  final activeRelay = resolveActiveRelayDisplay(
    preferredRelayId: preferredRelayId,
    groups: groups,
    pingsMs: pingsMs,
    isFa: isFa,
    routeMode: routeMode,
    isGlobalMode: !isEmergency && routeMode == AzadiRouteMode.globalReality,
    liveLatencyMs: liveLatencyMs,
    vpnStatus: vpnStatus,
    activeTransport: activeTransport,
  );
  if (isEmergency) {
    return activeRelay;
  }
  final title = switch (routeMode) {
    AzadiRouteMode.smartConnect => l10n.homePlanSmartTitle,
    AzadiRouteMode.autoDirect => l10n.homePlanTurboTitle,
    AzadiRouteMode.globalReality => l10n.homePlanGlobalTitle,
  };
  final isActiveSession = vpnStatus == VpnConnectionStatus.connected ||
      vpnStatus == VpnConnectionStatus.connecting;
  final subtitle = isActiveSession
      ? activeRelay.subtitle
      : switch (routeMode) {
          AzadiRouteMode.smartConnect => isFa
              ? 'تلاش خودکار Turbo ← فال‌بک به Global'
              : 'Auto Turbo → Global fallback',
          AzadiRouteMode.autoDirect => isFa
              ? 'Aether MASQUE • حداکثر سرعت مستقیم'
              : 'Aether MASQUE Direct • Max Speed',
          AzadiRouteMode.globalReality =>
            'sing-box • VLESS + XTLS-Vision + Reality',
        };
  final emblemCode = switch (routeMode) {
    AzadiRouteMode.smartConnect => 'auto',
    AzadiRouteMode.autoDirect => 'turbo',
    AzadiRouteMode.globalReality => 'global',
  };
  return (
    title: title,
    subtitle: subtitle,
    countryCode: emblemCode,
    pingMs: activeRelay.pingMs,
  );
}

/// Returns `true` when the current Free mode or active session transport uses
/// Cloudflare WARP (`Aether MASQUE` / `Aether WireGuard`).
bool isWarpRouteOrTransportActive({
  required String preferredRelayId,
  required AzadiRouteMode routeMode,
  required VpnConnectionStatus vpnStatus,
  String? activeTransport,
}) {
  if (preferredRelayId.startsWith('emergency:')) return false;
  if (routeMode == AzadiRouteMode.autoDirect) return true;
  final isActive = vpnStatus == VpnConnectionStatus.connected ||
      vpnStatus == VpnConnectionStatus.connecting;
  if (!isActive) return false;
  final normalized = activeTransport?.trim().toLowerCase() ?? '';
  return normalized.contains('aether') ||
      normalized.contains('warp') ||
      normalized.contains('masque');
}

/// Resolves the Home / Tray relay emblem so WARP sessions never display an `IR`
/// GeoIP flag (for example Cloudflare `104.28.x.x` edges) and always render
/// [AzadiWarpEmblemIcon] on the Home server card.
String resolveHomeCardEmblemCode({
  required String preferredRelayId,
  required AzadiRouteMode routeMode,
  required VpnConnectionStatus vpnStatus,
  required String defaultEmblemCode,
  String? activeTransport,
  String? exitCountryCode,
  bool suppressAllCountryFlagsForWarp = true,
}) {
  final isWarp = isWarpRouteOrTransportActive(
    preferredRelayId: preferredRelayId,
    routeMode: routeMode,
    vpnStatus: vpnStatus,
    activeTransport: activeTransport,
  );
  if (isWarp) {
    final normalizedCountry = exitCountryCode?.trim().toUpperCase() ?? '';
    if (suppressAllCountryFlagsForWarp ||
        normalizedCountry.isEmpty ||
        normalizedCountry == 'IR') {
      return 'warp';
    }
  }
  if (vpnStatus == VpnConnectionStatus.connected &&
      exitCountryCode != null &&
      CountryFlagIcon.isSupportedCountry(exitCountryCode)) {
    return exitCountryCode;
  }
  return defaultEmblemCode;
}

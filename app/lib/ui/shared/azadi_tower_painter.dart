import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/vpn/vpn_state.dart';
import 'azadi_tower_vector.dart';

Paint _aaPaint() => Paint()
  ..isAntiAlias = true
  ..filterQuality = ui.FilterQuality.high;

/// Trilinear mipmapped sampling (`FilterQuality.medium`) for downscaling
/// `2x` supersampled `ui.Image`s cleanly in Skia without Mitchell ringing.
Paint _imageDrawPaint() => Paint()
  ..isAntiAlias = true
  ..filterQuality = ui.FilterQuality.medium;

/// Complete 4-state color palette for Azadi Tower matching
/// `assets/azadi-connect-button-studio.html` lines 356-425 verbatim.
class AzadiTowerPalette {
  const AzadiTowerPalette({
    required this.glow1,
    required this.glow2,
    required this.rim,
    required this.rimOpacity,
    required this.t1Top,
    required this.t1Bot,
    required this.t2,
    required this.t3,
    required this.t4,
    required this.t5,
    required this.t6,
    required this.floor1,
    required this.floor2,
    required this.floor3,
    required this.rail,
    required this.refl,
    required this.marble1,
    required this.marble2,
    required this.marble3,
    required this.side1,
    required this.side2,
    required this.vault1,
    required this.vault2,
    required this.vault3,
    required this.vaultRib,
    required this.crown1,
    required this.crown2,
    required this.crown3,
    required this.sideAccent,
    required this.rib1,
    required this.rib2,
    required this.rib3,
    required this.pulseColor,
  });

  final Color glow1;
  final Color glow2;
  final Color rim;
  final double rimOpacity;
  final Color t1Top;
  final Color t1Bot;
  final Color t2;
  final Color t3;
  final Color t4;
  final Color t5;
  final Color t6;
  final Color floor1;
  final Color floor2;
  final Color floor3;
  final Color rail;
  final Color refl;
  final Color marble1;
  final Color marble2;
  final Color marble3;
  final Color side1;
  final Color side2;
  final Color vault1;
  final Color vault2;
  final Color vault3;
  final Color vaultRib;
  final Color crown1;
  final Color crown2;
  final Color crown3;
  final Color sideAccent;
  final Color rib1;
  final Color rib2;
  final Color rib3;
  final Color pulseColor;

  static const AzadiTowerPalette idle = AzadiTowerPalette(
    glow1: Color(0xFF334E82),
    glow2: Color(0xFF1A294B),
    rim: Color(0xFF94A3B8),
    rimOpacity: 0.22,
    t1Top: Color(0xFF1E293B),
    t1Bot: Color(0xFF273549),
    t2: Color(0xFF334155),
    t3: Color(0xFF475569),
    t4: Color(0xFF64748B),
    t5: Color(0xFF94A3B8),
    t6: Color(0xFFCBD5E1),
    floor1: Color(0xFFE2E8F0),
    floor2: Color(0xFF94A3B8),
    floor3: Color(0xFF475569),
    rail: Color(0xFFCBD5E1),
    refl: Color(0xFFCBD5E1),
    marble1: Color(0xFFF8FAFC),
    marble2: Color(0xFFF1EFEA),
    marble3: Color(0xFFE2DDD6),
    side1: Color(0xFFD6D2CA),
    side2: Color(0xFFB8B2A8),
    vault1: Color(0xFF1E293B),
    vault2: Color(0xFF334155),
    vault3: Color(0xFF283548),
    vaultRib: Color(0xFFE2E8F0),
    crown1: Color(0xFF64748B),
    crown2: Color(0xFF475569),
    crown3: Color(0xFF334155),
    sideAccent: Color(0xFF475569),
    rib1: Color(0xFF94A3B8),
    rib2: Color(0xFF64748B),
    rib3: Color(0xFF475569),
    pulseColor: Color(0xFF94A3B8),
  );

  static const AzadiTowerPalette connecting = AzadiTowerPalette(
    glow1: Color(0xFFB45309),
    glow2: Color(0xFF78350F),
    rim: Color(0xFFFDE047),
    rimOpacity: 0.28,
    t1Top: Color(0xFF5C2409),
    t1Bot: Color(0xFF6E2D0C),
    t2: Color(0xFF7C340E),
    t3: Color(0xFFA1460B),
    t4: Color(0xFFD97706),
    t5: Color(0xFFFBBF24),
    t6: Color(0xFFFFFBEB),
    floor1: Color(0xFFFFFFFF),
    floor2: Color(0xFFFBBF24),
    floor3: Color(0xFFB45309),
    rail: Color(0xFFFDE68A),
    refl: Color(0xFFFDE047),
    marble1: Color(0xFFFFFFFF),
    marble2: Color(0xFFFCF9F4),
    marble3: Color(0xFFF2EAE0),
    side1: Color(0xFFE6DDD0),
    side2: Color(0xFFC8BAA6),
    vault1: Color(0xFF5A240A),
    vault2: Color(0xFF92400E),
    vault3: Color(0xFF78350F),
    vaultRib: Color(0xFFFEF3C7),
    crown1: Color(0xFFD97706),
    crown2: Color(0xFFB45309),
    crown3: Color(0xFF92400E),
    sideAccent: Color(0xFFB45309),
    rib1: Color(0xFFFBBF24),
    rib2: Color(0xFFD97706),
    rib3: Color(0xFFB45309),
    pulseColor: Color(0xFFFEF08A),
  );

  static const AzadiTowerPalette connected = AzadiTowerPalette(
    glow1: Color(0xFF0F766E),
    glow2: Color(0xFF1E3A8A),
    rim: Color(0xFF5EEAD4),
    rimOpacity: 0.36,
    t1Top: Color(0xFF07444E),
    t1Bot: Color(0xFF09525C),
    t2: Color(0xFF0A616A),
    t3: Color(0xFF0D7B7D),
    t4: Color(0xFF129A94),
    t5: Color(0xFF34D3C2),
    t6: Color(0xFFECFEFF),
    floor1: Color(0xFFFFFFFF),
    floor2: Color(0xFF34D3C2),
    floor3: Color(0xFF0D7B7D),
    rail: Color(0xFF99F6E4),
    refl: Color(0xFF5EEAD4),
    marble1: Color(0xFFFFFFFF),
    marble2: Color(0xFFFCF9F4),
    marble3: Color(0xFFF2EAE0),
    side1: Color(0xFFE6DDD0),
    side2: Color(0xFFC8BAA6),
    vault1: Color(0xFF084C49),
    vault2: Color(0xFF0F766E),
    vault3: Color(0xFF0A5E63),
    vaultRib: Color(0xFFF7F1E8),
    crown1: Color(0xFF14B8A6),
    crown2: Color(0xFF0D9488),
    crown3: Color(0xFF0B5F66),
    sideAccent: Color(0xFF0D9488),
    rib1: Color(0xFF2DD4BF),
    rib2: Color(0xFF14B8A6),
    rib3: Color(0xFF0D9488),
    pulseColor: Color(0xFF5EEAD4),
  );

  static const AzadiTowerPalette error = AzadiTowerPalette(
    glow1: Color(0xFF991B1B),
    glow2: Color(0xFF7F1D1D),
    rim: Color(0xFFFCA5A5),
    rimOpacity: 0.42,
    t1Top: Color(0xFF4C0E18),
    t1Bot: Color(0xFF5E121E),
    t2: Color(0xFF741623),
    t3: Color(0xFF991B1B),
    t4: Color(0xFFDC2626),
    t5: Color(0xFFF87171),
    t6: Color(0xFFFEE2E2),
    floor1: Color(0xFFFEE2E2),
    floor2: Color(0xFFEF4444),
    floor3: Color(0xFF991B1B),
    rail: Color(0xFFFCA5A5),
    refl: Color(0xFFFCA5A5),
    marble1: Color(0xFFFFFFFF),
    marble2: Color(0xFFFAF7F5),
    marble3: Color(0xFFEDE6E1),
    side1: Color(0xFFE4DCD6),
    side2: Color(0xFFC4B7B0),
    vault1: Color(0xFF54101A),
    vault2: Color(0xFF991B1B),
    vault3: Color(0xFF7F1D1D),
    vaultRib: Color(0xFFFEE2E2),
    crown1: Color(0xFFDC2626),
    crown2: Color(0xFFB91C1C),
    crown3: Color(0xFF991B1B),
    sideAccent: Color(0xFFB91C1C),
    rib1: Color(0xFFF87171),
    rib2: Color(0xFFDC2626),
    rib3: Color(0xFFB91C1C),
    pulseColor: Color(0xFFFCA5A5),
  );

  static AzadiTowerPalette forStatus(VpnConnectionStatus status) {
    return switch (status) {
      VpnConnectionStatus.idle => idle,
      VpnConnectionStatus.connecting => connecting,
      VpnConnectionStatus.connected => connected,
      VpnConnectionStatus.error => error,
    };
  }

  static AzadiTowerPalette lerp(
    AzadiTowerPalette a,
    AzadiTowerPalette b,
    double t,
  ) {
    if (t <= 0.0 || identical(a, b)) return a;
    if (t >= 1.0) return b;
    return AzadiTowerPalette(
      glow1: Color.lerp(a.glow1, b.glow1, t)!,
      glow2: Color.lerp(a.glow2, b.glow2, t)!,
      rim: Color.lerp(a.rim, b.rim, t)!,
      rimOpacity: ui.lerpDouble(a.rimOpacity, b.rimOpacity, t)!,
      t1Top: Color.lerp(a.t1Top, b.t1Top, t)!,
      t1Bot: Color.lerp(a.t1Bot, b.t1Bot, t)!,
      t2: Color.lerp(a.t2, b.t2, t)!,
      t3: Color.lerp(a.t3, b.t3, t)!,
      t4: Color.lerp(a.t4, b.t4, t)!,
      t5: Color.lerp(a.t5, b.t5, t)!,
      t6: Color.lerp(a.t6, b.t6, t)!,
      floor1: Color.lerp(a.floor1, b.floor1, t)!,
      floor2: Color.lerp(a.floor2, b.floor2, t)!,
      floor3: Color.lerp(a.floor3, b.floor3, t)!,
      rail: Color.lerp(a.rail, b.rail, t)!,
      refl: Color.lerp(a.refl, b.refl, t)!,
      marble1: Color.lerp(a.marble1, b.marble1, t)!,
      marble2: Color.lerp(a.marble2, b.marble2, t)!,
      marble3: Color.lerp(a.marble3, b.marble3, t)!,
      side1: Color.lerp(a.side1, b.side1, t)!,
      side2: Color.lerp(a.side2, b.side2, t)!,
      vault1: Color.lerp(a.vault1, b.vault1, t)!,
      vault2: Color.lerp(a.vault2, b.vault2, t)!,
      vault3: Color.lerp(a.vault3, b.vault3, t)!,
      vaultRib: Color.lerp(a.vaultRib, b.vaultRib, t)!,
      crown1: Color.lerp(a.crown1, b.crown1, t)!,
      crown2: Color.lerp(a.crown2, b.crown2, t)!,
      crown3: Color.lerp(a.crown3, b.crown3, t)!,
      sideAccent: Color.lerp(a.sideAccent, b.sideAccent, t)!,
      rib1: Color.lerp(a.rib1, b.rib1, t)!,
      rib2: Color.lerp(a.rib2, b.rib2, t)!,
      rib3: Color.lerp(a.rib3, b.rib3, t)!,
      pulseColor: Color.lerp(a.pulseColor, b.pulseColor, t)!,
    );
  }
}

/// Visual frame parameters driving the shared Azadi Tower Squircle renderer.
class AzadiTowerFrame {
  const AzadiTowerFrame({
    required this.palette,
    this.glowOpacity = 1.0,
    this.tunnelScales = const [1, 1, 1, 1, 1, 1],
    this.tunnelBrightness = const [1, 1, 1, 1, 1, 1],
    this.tunnelOpacities = const [1, 1, 1, 1, 1, 1],
    this.crownBrightness = const [1, 1, 1, 1, 1],
    this.crownOpacities = const [1, 1, 1, 1, 1],
    this.horizonScaleX = 1.0,
    this.horizonOpacity = 1.0,
    this.monumentScale = 1.0,
    this.monumentOffsetX = 0.0,
    this.ribDrawProgress = 1.0,
    this.ribPulseStart,
    this.ribPulseEnd,
    this.ribPulseOpacity = 0.0,
    this.wingPulseStart,
    this.wingPulseEnd,
    this.wingPulseOpacity = 0.0,
    this.comet1Start,
    this.comet2Start,
    this.borderSealProgress = 0.0,
    this.borderSealOpacity = 0.0,
    this.borderSealColor = const Color(0xFF2DD4BF),
    this.rimOverrideColor,
    this.rimOverrideOpacity,
  });

  final AzadiTowerPalette palette;
  final double glowOpacity;
  final List<double> tunnelScales;
  final List<double> tunnelBrightness;
  final List<double> tunnelOpacities;
  final List<double> crownBrightness;
  final List<double> crownOpacities;
  final double horizonScaleX;
  final double horizonOpacity;
  final double monumentScale;
  final double monumentOffsetX;
  final double ribDrawProgress;
  final double? ribPulseStart;
  final double? ribPulseEnd;
  final double ribPulseOpacity;
  final double? wingPulseStart;
  final double? wingPulseEnd;
  final double wingPulseOpacity;
  final double? comet1Start;
  final double? comet2Start;
  final double borderSealProgress;
  final double borderSealOpacity;
  final Color borderSealColor;
  final Color? rimOverrideColor;
  final double? rimOverrideOpacity;
}

/// Shared 512x512 Azadi Tower Squircle renderer used by both the Connect Button
/// and the 1.7s Portal Awakening Splash Screen.
abstract final class AzadiTowerRenderer {
  static final Map<String, ui.Image> _staticRasterCache = <String, ui.Image>{};

  static void _cacheImage(String key, ui.Image image) {
    if (_staticRasterCache.length >= 48) {
      final oldestKey = _staticRasterCache.keys.first;
      _staticRasterCache.remove(oldestKey);
    }
    _staticRasterCache[key] = image;
  }

  static String? _steadyPaletteKey(AzadiTowerPalette p) {
    if (identical(p, AzadiTowerPalette.idle)) return 'idle';
    if (identical(p, AzadiTowerPalette.connecting)) return 'connecting';
    if (identical(p, AzadiTowerPalette.connected)) return 'connected';
    if (identical(p, AzadiTowerPalette.error)) return 'error';
    return null;
  }

  /// Renders a deterministic `512x512` tower layer, using a cached `2x`
  /// supersampled `ui.Image` when drawn at desktop/mobile icon sizes (`<= 320px`,
  /// including the `214px` Connect Button) so diagonal monument edges remain
  /// smooth on `1.0x` Windows displays.
  static void paintStaticCached(
    Canvas canvas,
    Size dstSize,
    String cacheKey,
    void Function(Canvas canvas512) draw512, {
    Size? targetLogicalSize,
  }) {
    if (dstSize.width <= 0 || dstSize.height <= 0) return;
    final rasterSize = targetLogicalSize ?? dstSize;

    if (rasterSize.width <= 320.0 && rasterSize.height <= 320.0) {
      const double supersample = 2.0;
      final imgW = math.max(2, (rasterSize.width * supersample).round());
      final imgH = math.max(2, (rasterSize.height * supersample).round());
      final key = '${cacheKey}_${imgW}x$imgH';
      var image = _staticRasterCache[key];
      if (image == null) {
        final recorder = ui.PictureRecorder();
        final recCanvas = Canvas(recorder);
        recCanvas.scale(imgW / 512.0, imgH / 512.0);
        draw512(recCanvas);
        final picture = recorder.endRecording();
        image = picture.toImageSync(imgW, imgH);
        picture.dispose();
        _cacheImage(key, image);
      }
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, imgW.toDouble(), imgH.toDouble()),
        Offset.zero & dstSize,
        _imageDrawPaint(),
      );
      return;
    }

    canvas.save();
    canvas.scale(dstSize.width / 512.0, dstSize.height / 512.0);
    draw512(canvas);
    canvas.restore();
  }

  /// Paints the static Connected Azadi Tower Squircle logo using `2x`
  /// supersampling at small icon sizes (such as the `38x38` desktop sidebar).
  static void paintStaticConnectedLogo(Canvas canvas, Size size) {
    paintStaticCached(canvas, size, 'logo_connected_full', (c) {
      paint(
        c,
        const Size(512, 512),
        const AzadiTowerFrame(palette: AzadiTowerPalette.connected),
      );
    });
  }

  static Color adjustBrightness(Color color, double factor) {
    if (factor > 1.0) {
      final t = ((factor - 1.0) * 0.68).clamp(0.0, 0.78);
      return Color.lerp(color, const Color(0xFFFFFFFF), t)!;
    }
    if (factor < 1.0) {
      final t = ((1.0 - factor) * 0.75).clamp(0.0, 0.60);
      return Color.lerp(color, const Color(0xFF000000), t)!;
    }
    return color;
  }

  static void paint(
    Canvas canvas,
    Size size,
    AzadiTowerFrame frame,
  ) {
    final sx = size.width / 512.0;
    final sy = size.height / 512.0;
    final p = frame.palette;

    canvas.save();
    canvas.scale(sx, sy);

    // 1. Squircle clip + Hero Sky background
    canvas.save();
    canvas.clipRRect(AzadiTowerVector.outerSquircle, doAntiAlias: true);

    paintSkyBackground(canvas, p, frame.glowOpacity);
    final paletteKey = (frame.monumentOffsetX.abs() < 0.0001 &&
            (frame.monumentScale - 1.0).abs() < 0.0001 &&
            size.width <= 320.0)
        ? _steadyPaletteKey(p)
        : null;
    final hasSteadyTunnel = paletteKey != null &&
        frame.horizonScaleX == 1.0 &&
        frame.horizonOpacity == 1.0 &&
        frame.tunnelScales.every((s) => (s - 1.0).abs() < 0.0001) &&
        frame.tunnelBrightness.every((b) => (b - 1.0).abs() < 0.0001) &&
        frame.tunnelOpacities.every((o) => (o - 1.0).abs() < 0.0001);
    if (hasSteadyTunnel) {
      paintStaticCached(
        canvas,
        const Size(512, 512),
        'tunnel_$paletteKey',
        (c) => paintTunnelAndHorizon(c, frame),
        targetLogicalSize: size,
      );
    } else {
      paintTunnelAndHorizon(canvas, frame);
    }

    // 4. Azadi Monument (supports springLock scale & appleShake offsetX)
    canvas.save();
    canvas.translate(frame.monumentOffsetX, 0);
    if ((frame.monumentScale - 1.0).abs() > 0.0001) {
      canvas.translate(256, 245.5);
      canvas.scale(frame.monumentScale, frame.monumentScale);
      canvas.translate(-256, -245.5);
    }

    if (paletteKey != null) {
      paintStaticCached(
        canvas,
        const Size(512, 512),
        'shell_$paletteKey',
        (c) => paintMonumentStaticShell(c, p),
        targetLogicalSize: size,
      );
      paintWingPulse(canvas, frame);
      paintStaticCached(
        canvas,
        const Size(512, 512),
        'vault_marble_$paletteKey',
        (c) => paintMonumentVaultAndMarble(c, p),
        targetLogicalSize: size,
      );
    } else {
      paintMonumentStaticShell(canvas, p);
      paintWingPulse(canvas, frame);
      paintMonumentVaultAndMarble(canvas, p);
    }
    paintCrownAndRibs(
      canvas,
      frame,
      staticRibPaletteKey:
          (paletteKey != null && frame.ribDrawProgress >= 0.999)
              ? paletteKey
              : null,
      targetLogicalSize: size,
    );

    canvas.restore(); // monument
    canvas.restore(); // outerSquircle clip

    // 5. Base rim & 6. Border comets
    paintRim(canvas, frame);
    paintBorderComets(canvas, frame);

    canvas.restore();
  }

  /// Paints the static Hero Sky squircle gradient + ambient radial glow (`512x512` space).
  static void paintSkyBackground(
    Canvas canvas,
    AzadiTowerPalette p,
    double glowOpacity,
  ) {
    final skyPaint = _aaPaint()
      ..shader = const LinearGradient(
        begin: Alignment(-0.76, -1.0),
        end: Alignment(0.76, 1.0),
        stops: [0.0, 0.5, 1.0],
        colors: [
          Color(0xFF090E1C),
          Color(0xFF111C35),
          Color(0xFF1A294B),
        ],
      ).createShader(const Rect.fromLTWH(0, 0, 512, 512));
    canvas.drawRect(const Rect.fromLTWH(0, 0, 512, 512), skyPaint);

    if (glowOpacity > 0.001) {
      final glowPaint = _aaPaint()
        ..shader = RadialGradient(
          center: const Alignment(0.0, 0.36),
          radius: 1.04,
          stops: const [0.0, 0.55, 1.0],
          colors: [
            p.glow1.withValues(alpha: 0.42 * glowOpacity),
            p.glow2.withValues(alpha: 0.16 * glowOpacity),
            const Color(0x00090E1C),
          ],
        ).createShader(const Rect.fromLTWH(0, 0, 512, 512));
      canvas.drawRect(const Rect.fromLTWH(0, 0, 512, 512), glowPaint);
    }
  }

  /// Paints the 6-step perspective tunnel, rails, and horizon light bar (`512x512` space).
  static void paintTunnelAndHorizon(Canvas canvas, AzadiTowerFrame frame) {
    final p = frame.palette;
    canvas.save();
    canvas.clipPath(AzadiTowerVector.tunnelClip, doAntiAlias: true);

    _drawScaledTunnelStep(
      canvas,
      AzadiTowerVector.tunnelSteps[0],
      center: const Offset(256, 342),
      scale: frame.tunnelScales[0],
      paint: _aaPaint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            adjustBrightness(p.t1Top, frame.tunnelBrightness[0])
                .withValues(alpha: frame.tunnelOpacities[0]),
            adjustBrightness(p.t1Bot, frame.tunnelBrightness[0])
                .withValues(alpha: frame.tunnelOpacities[0]),
          ],
        ).createShader(const Rect.fromLTWH(170, 274, 172, 136)),
    );

    final tunnelColors = <Color>[p.t2, p.t3, p.t4, p.t5, p.t6];
    const tunnelCenters = <Offset>[
      Offset(256, 348),
      Offset(256, 354.25),
      Offset(256, 360),
      Offset(256, 365.5),
      Offset(256, 370.25),
    ];

    for (var i = 0; i < tunnelColors.length; i++) {
      final stepIdx = i + 1;
      _drawScaledTunnelStep(
        canvas,
        AzadiTowerVector.tunnelSteps[stepIdx],
        center: tunnelCenters[i],
        scale: frame.tunnelScales[stepIdx],
        paint: _aaPaint()
          ..color = adjustBrightness(
            tunnelColors[i],
            frame.tunnelBrightness[stepIdx],
          ).withValues(alpha: frame.tunnelOpacities[stepIdx]),
      );
    }

    final floorPaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.48, 1.0],
        colors: [
          p.floor1.withValues(alpha: 0.82),
          p.floor2.withValues(alpha: 0.46),
          p.floor3.withValues(alpha: 0.30),
        ],
      ).createShader(const Rect.fromLTWH(174, 381.5, 164, 26.5));
    canvas.drawPath(AzadiTowerVector.tunnelFloor, floorPaint);

    final railPaint = _aaPaint()
      ..color = p.rail.withValues(alpha: 0.50)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      AzadiTowerVector.railLeftStart,
      AzadiTowerVector.railLeftEnd,
      railPaint,
    );
    canvas.drawLine(
      AzadiTowerVector.railRightStart,
      AzadiTowerVector.railRightEnd,
      railPaint,
    );
    canvas.restore(); // tunnelClip

    if (frame.horizonOpacity > 0.001) {
      canvas.save();
      canvas.translate(256, 418.5);
      canvas.scale(frame.horizonScaleX, 1.0);
      canvas.translate(-256, -418.5);
      final horizonPaint = _aaPaint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          stops: const [0.0, 0.5, 1.0],
          colors: [
            p.refl.withValues(alpha: 0),
            p.refl.withValues(alpha: 0.64 * frame.horizonOpacity),
            p.refl.withValues(alpha: 0),
          ],
        ).createShader(const Rect.fromLTWH(116, 417, 280, 3));
      canvas.drawRRect(AzadiTowerVector.horizonRect, horizonPaint);
      canvas.restore();
    }
  }

  /// Paints the static side wings and accents (`512x512` space).
  static void paintMonumentStaticShell(Canvas canvas, AzadiTowerPalette p) {
    final sideWingPaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [p.side1, p.side2],
      ).createShader(const Rect.fromLTWH(158, 83, 196, 206));
    canvas.drawPath(AzadiTowerVector.leftWingBody, sideWingPaint);
    canvas.drawPath(AzadiTowerVector.rightWingBody, sideWingPaint);

    final sideAccentPaint = _aaPaint()..color = p.sideAccent;
    for (final rect in AzadiTowerVector.wingAccents) {
      canvas.drawRRect(rect, sideAccentPaint);
    }
  }

  static void paintWingPulse(Canvas canvas, AzadiTowerFrame frame) {
    if (frame.wingPulseOpacity > 0.001 &&
        frame.wingPulseStart != null &&
        frame.wingPulseEnd != null) {
      final wingPulsePaint = _aaPaint()
        ..color = frame.palette.pulseColor
            .withValues(alpha: frame.wingPulseOpacity)
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      for (final path in AzadiTowerVector.wingPulsePaths) {
        _drawPathSegment(
          canvas,
          path,
          frame.wingPulseStart!,
          frame.wingPulseEnd!,
          wingPulsePaint,
        );
      }
    }
  }

  /// Paints the static Muqarnas vault ceiling and cream marble front body (`512x512`).
  static void paintMonumentVaultAndMarble(Canvas canvas, AzadiTowerPalette p) {
    canvas.save();
    canvas.clipPath(AzadiTowerVector.vaultClip, doAntiAlias: true);
    final vaultPaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.55, 1.0],
        colors: [
          p.vault1.withValues(alpha: 0.94),
          p.vault2.withValues(alpha: 0.94),
          p.vault3.withValues(alpha: 0.94),
        ],
      ).createShader(const Rect.fromLTWH(150, 180, 212, 235));
    canvas.drawRect(const Rect.fromLTWH(150, 180, 212, 235), vaultPaint);

    final vaultRibPaint = _aaPaint()
      ..color = p.vaultRib.withValues(alpha: 0.90)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final rib in AzadiTowerVector.vaultRibs) {
      canvas.drawPath(rib, vaultRibPaint);
    }
    canvas.restore(); // vaultClip

    final marblePaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.52, 1.0],
        colors: [p.marble1, p.marble2, p.marble3],
      ).createShader(const Rect.fromLTWH(68, 82, 376, 326));
    canvas.drawPath(AzadiTowerVector.frontBody, marblePaint);
  }

  /// Paints the static base leg ribs (`512x512`, clipped inside `frontBody`).
  static void paintMonumentBaseLegRibs(Canvas canvas, AzadiTowerPalette p) {
    canvas.save();
    canvas.clipPath(AzadiTowerVector.frontBody, doAntiAlias: true);
    final baseRibPaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.18, 0.48, 1.0],
        colors: [
          p.rib1.withValues(alpha: 0.0),
          p.rib1.withValues(alpha: 0.45),
          p.rib2.withValues(alpha: 0.88),
          p.rib3,
        ],
      ).createShader(const Rect.fromLTWH(98, 192, 316, 216))
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final rib in AzadiTowerVector.legRibPaths) {
      canvas.drawPath(rib, baseRibPaint);
    }
    canvas.restore();
  }

  /// Paints the 5 crown windows and animated/pulsing leg ribs (`512x512`).
  static void paintCrownAndRibs(
    Canvas canvas,
    AzadiTowerFrame frame, {
    String? staticRibPaletteKey,
    Size? targetLogicalSize,
    bool paintBaseRibs = true,
  }) {
    final p = frame.palette;
    for (var i = 0; i < AzadiTowerVector.crownWindows.length; i++) {
      final b = frame.crownBrightness[i];
      final op = frame.crownOpacities[i];
      final crownPaint = _aaPaint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.55, 1.0],
          colors: [
            adjustBrightness(p.crown1, b).withValues(alpha: op),
            adjustBrightness(p.crown2, b).withValues(alpha: op),
            adjustBrightness(p.crown3, b).withValues(alpha: op),
          ],
        ).createShader(const Rect.fromLTWH(215, 95, 82, 25));
      canvas.drawPath(AzadiTowerVector.crownWindows[i], crownPaint);
    }

    if (!paintBaseRibs) {
      if (frame.ribPulseOpacity > 0.001 &&
          frame.ribPulseStart != null &&
          frame.ribPulseEnd != null) {
        canvas.save();
        canvas.clipPath(AzadiTowerVector.frontBody, doAntiAlias: true);
        final pulsePaint = _aaPaint()
          ..color = p.pulseColor.withValues(alpha: frame.ribPulseOpacity)
          ..strokeWidth = 4.4
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        for (final rib in AzadiTowerVector.legRibPaths) {
          _drawPathSegment(
            canvas,
            rib,
            frame.ribPulseStart!,
            frame.ribPulseEnd!,
            pulsePaint,
          );
        }
        canvas.restore();
      }
      return;
    }

    if (staticRibPaletteKey != null && frame.ribDrawProgress >= 0.999) {
      paintStaticCached(
        canvas,
        const Size(512, 512),
        'base_ribs_$staticRibPaletteKey',
        (c) => paintMonumentBaseLegRibs(c, p),
        targetLogicalSize: targetLogicalSize,
      );
      if (frame.ribPulseOpacity > 0.001 &&
          frame.ribPulseStart != null &&
          frame.ribPulseEnd != null) {
        canvas.save();
        canvas.clipPath(AzadiTowerVector.frontBody, doAntiAlias: true);
        final pulsePaint = _aaPaint()
          ..color = p.pulseColor.withValues(alpha: frame.ribPulseOpacity)
          ..strokeWidth = 4.4
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        for (final rib in AzadiTowerVector.legRibPaths) {
          _drawPathSegment(
            canvas,
            rib,
            frame.ribPulseStart!,
            frame.ribPulseEnd!,
            pulsePaint,
          );
        }
        canvas.restore();
      }
      return;
    }

    canvas.save();
    canvas.clipPath(AzadiTowerVector.frontBody, doAntiAlias: true);
    final baseRibPaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.18, 0.48, 1.0],
        colors: [
          p.rib1.withValues(alpha: 0.0),
          p.rib1.withValues(alpha: 0.45),
          p.rib2.withValues(alpha: 0.88),
          p.rib3,
        ],
      ).createShader(const Rect.fromLTWH(98, 192, 316, 216))
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final rib in AzadiTowerVector.legRibPaths) {
      if (frame.ribDrawProgress >= 0.999) {
        canvas.drawPath(rib, baseRibPaint);
      } else if (frame.ribDrawProgress > 0.001) {
        _drawPathSegment(
          canvas,
          rib,
          0.0,
          frame.ribDrawProgress.clamp(0.0, 1.0),
          baseRibPaint,
        );
      }
    }

    if (frame.ribPulseOpacity > 0.001 &&
        frame.ribPulseStart != null &&
        frame.ribPulseEnd != null) {
      final pulsePaint = _aaPaint()
        ..color = p.pulseColor.withValues(alpha: frame.ribPulseOpacity)
        ..strokeWidth = 4.4
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      for (final rib in AzadiTowerVector.legRibPaths) {
        _drawPathSegment(
          canvas,
          rib,
          frame.ribPulseStart!,
          frame.ribPulseEnd!,
          pulsePaint,
        );
      }
    }
    canvas.restore(); // frontBody clip
  }

  /// Paints the static outer Squircle rim (`512x512` space).
  static void paintRim(Canvas canvas, AzadiTowerFrame frame) {
    final p = frame.palette;
    final rimColor = frame.rimOverrideColor ?? p.rim;
    final rimAlpha = frame.rimOverrideOpacity ?? p.rimOpacity;
    canvas.drawRRect(
      AzadiTowerVector.baseRimRRect,
      _aaPaint()
        ..color = rimColor.withValues(alpha: rimAlpha)
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );
  }

  static void paintBorderComets(Canvas canvas, AzadiTowerFrame frame) {
    // 6. Dual orbiting border comets (CONNECTING)
    if (frame.comet1Start != null) {
      drawWrappedPathSegment(
        canvas,
        AzadiTowerVector.borderTrackPath,
        frame.comet1Start!,
        0.22,
        _aaPaint()
          ..color = const Color(0xFFFEF08A)
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
    if (frame.comet2Start != null) {
      drawWrappedPathSegment(
        canvas,
        AzadiTowerVector.borderTrackPath,
        frame.comet2Start!,
        0.14,
        _aaPaint()
          ..color = const Color(0xFFF59E0B).withValues(alpha: 0.55)
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }

    // 7. Border seal (CONNECTED lock-in / ERROR heartbeat)
    if (frame.borderSealOpacity > 0.001 && frame.borderSealProgress > 0.001) {
      final sealPaint = _aaPaint()
        ..color = frame.borderSealColor.withValues(alpha: frame.borderSealOpacity)
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      if (frame.borderSealProgress >= 0.999) {
        canvas.drawRRect(AzadiTowerVector.borderTrackRRect, sealPaint);
      } else {
        drawWrappedPathSegment(
          canvas,
          AzadiTowerVector.borderTrackPath,
          0.45,
          frame.borderSealProgress,
          sealPaint,
        );
      }
    }
  }

  static void _drawScaledTunnelStep(
    Canvas canvas,
    Path path, {
    required Offset center,
    required double scale,
    required Paint paint,
  }) {
    if ((scale - 1.0).abs() < 0.0001) {
      canvas.drawPath(path, paint);
      return;
    }
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale, scale);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  static void _drawPathSegment(
    Canvas canvas,
    Path path,
    double startFraction,
    double endFraction,
    Paint paint,
  ) {
    final s = startFraction.clamp(0.0, 1.0);
    final e = endFraction.clamp(0.0, 1.0);
    if (e <= s) return;
    if (s <= 0.0 && e >= 1.0) {
      canvas.drawPath(path, paint);
      return;
    }
    for (final metric in AzadiTowerVector.metricsFor(path)) {
      final len = metric.length;
      canvas.drawPath(metric.extractPath(s * len, e * len), paint);
    }
  }

  /// Draws a normalized segment `[startFraction, startFraction + lengthFraction]`
  /// wrapping smoothly around closed contours such as the Squircle rim.
  static void drawWrappedPathSegment(
    Canvas canvas,
    Path path,
    double startFraction,
    double lengthFraction,
    Paint paint,
  ) {
    if (lengthFraction <= 0.001) return;
    final normStart = startFraction - startFraction.floorToDouble();
    final clampedLen = math.min(lengthFraction, 1.0);

    for (final metric in AzadiTowerVector.metricsFor(path)) {
      final len = metric.length;
      final dStart = normStart * len;
      final dEnd = dStart + clampedLen * len;
      if (dEnd <= len) {
        canvas.drawPath(metric.extractPath(dStart, dEnd), paint);
      } else {
        canvas.drawPath(metric.extractPath(dStart, len), paint);
        canvas.drawPath(metric.extractPath(0, dEnd - len), paint);
      }
    }
  }
}

/// Renders the static Connected Azadi Tower Squircle logo at any icon size
/// with `2x` supersampled raster caching on small sizes.
class AzadiStaticLogoPainter extends CustomPainter {
  const AzadiStaticLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    AzadiTowerRenderer.paintStaticConnectedLogo(canvas, size);
  }

  @override
  bool shouldRepaint(covariant AzadiStaticLogoPainter oldDelegate) => false;
}

/// Renders the exact official `AZADI •))) VPN` wordmark (`-4 72 612 96` viewBox)
/// with per-arc opacity/glow controls for the 3 Splash signal waves (`w1..w3`).
class AzadiWordmarkPainter extends CustomPainter {
  const AzadiWordmarkPainter({
    required this.isLight,
    this.waveOpacities = const [1.0, 1.0, 1.0],
    this.waveOffsetsX = const [0.0, 0.0, 0.0],
    this.waveBrightness = const [1.0, 1.0, 1.0],
    this.drawLetters = true,
    this.drawWaves = true,
  });

  final bool isLight;
  final List<double> waveOpacities;
  final List<double> waveOffsetsX;
  final List<double> waveBrightness;
  final bool drawLetters;
  final bool drawWaves;

  bool get _hasDefaultWaves =>
      waveOpacities[0] == 1.0 &&
      waveOpacities[1] == 1.0 &&
      waveOpacities[2] == 1.0 &&
      waveOffsetsX[0] == 0.0 &&
      waveOffsetsX[1] == 0.0 &&
      waveOffsetsX[2] == 0.0 &&
      waveBrightness[0] == 1.0 &&
      waveBrightness[1] == 1.0 &&
      waveBrightness[2] == 1.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    if (drawLetters && size.height <= 112.0) {
      final includeWavesInCache = drawWaves && _hasDefaultWaves;
      const double supersample = 2.0;
      final imgW = math.max(2, (size.width * supersample).round());
      final imgH = math.max(2, (size.height * supersample).round());
      final cacheKey =
          'wordmark_${isLight}_${includeWavesInCache}_${imgW}x$imgH';
      var image = AzadiTowerRenderer._staticRasterCache[cacheKey];
      if (image == null) {
        final recorder = ui.PictureRecorder();
        final recCanvas = Canvas(recorder);
        recCanvas.scale(imgW / 612.0, imgH / 96.0);
        recCanvas.translate(4.0, -72.0);
        _paintLetters(recCanvas);
        if (includeWavesInCache) {
          _paintWaves(recCanvas);
        }
        final picture = recorder.endRecording();
        image = picture.toImageSync(imgW, imgH);
        picture.dispose();
        AzadiTowerRenderer._cacheImage(cacheKey, image);
      }

      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, imgW.toDouble(), imgH.toDouble()),
        Offset.zero & size,
        _imageDrawPaint(),
      );

      if (drawWaves && !includeWavesInCache) {
        canvas.save();
        canvas.scale(size.width / 612.0, size.height / 96.0);
        canvas.translate(4.0, -72.0);
        _paintWaves(canvas);
        canvas.restore();
      }
      return;
    }

    canvas.save();
    canvas.scale(size.width / 612.0, size.height / 96.0);
    canvas.translate(4.0, -72.0);
    if (drawLetters) {
      _paintLetters(canvas);
    }
    if (drawWaves) {
      _paintWaves(canvas);
    }
    canvas.restore();
  }

  void _paintLetters(Canvas canvas) {
    final bodyPaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: isLight ? const [0.0, 1.0] : const [0.0, 0.52, 1.0],
        colors: isLight
            ? const [Color(0xFF111C35), Color(0xFF090E1C)]
            : const [
                Color(0xFFFFFFFF),
                Color(0xFFFCF9F4),
                Color(0xFFF2EAE0),
              ],
      ).createShader(const Rect.fromLTWH(0, 75, 400, 87));

    final crownPaint = isLight
        ? (_aaPaint()..color = const Color(0xFF2DD4BF))
        : (_aaPaint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.52, 1.0],
            colors: [
              Color(0xFF0D9488),
              Color(0xFF0F766E),
              Color(0xFF0B5F66),
            ],
          ).createShader(const Rect.fromLTWH(0, 80, 300, 35)));

    final diamondPaint =
        isLight ? (_aaPaint()..color = const Color(0xFF14B8A6)) : crownPaint;

    final keyPaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.52, 1.0],
        colors: isLight
            ? const [
                Color(0xFF5EEAD4),
                Color(0xFF2DD4BF),
                Color(0xFF14B8A6),
              ]
            : const [
                Color(0xFF0F766E),
                Color(0xFF0B5F66),
                Color(0xFF07444E),
              ],
      ).createShader(const Rect.fromLTWH(349, 86, 30, 64));

    final vpnPaint = _aaPaint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.52, 1.0],
        colors: isLight
            ? const [
                Color(0xFF0D9488),
                Color(0xFF0F766E),
                Color(0xFF0B5F66),
              ]
            : const [
                Color(0xFF5EEAD4),
                Color(0xFF2DD4BF),
                Color(0xFF14B8A6),
              ],
      ).createShader(const Rect.fromLTWH(419, 78, 190, 86));

    // A Z A D I
    canvas.drawPath(AzadiWordmarkVector.a1Body, bodyPaint);
    canvas.drawPath(AzadiWordmarkVector.a2Body, bodyPaint);
    for (final arch in AzadiWordmarkVector.aArches) {
      canvas.drawPath(arch, crownPaint);
    }
    for (final diamond in AzadiWordmarkVector.aDiamonds) {
      canvas.drawPath(diamond, diamondPaint);
    }
    canvas.drawPath(AzadiWordmarkVector.letterZ, bodyPaint);
    canvas.drawPath(AzadiWordmarkVector.letterD, bodyPaint);
    canvas.drawPath(AzadiWordmarkVector.letterIBody, bodyPaint);
    canvas.drawPath(AzadiWordmarkVector.letterIKey, keyPaint);

    // VPN
    canvas.drawPath(AzadiWordmarkVector.letterV, vpnPaint);
    canvas.drawPath(AzadiWordmarkVector.letterP, vpnPaint);
    canvas.drawPath(AzadiWordmarkVector.letterN, vpnPaint);
  }

  void _paintWaves(Canvas canvas) {
    final waveColors = isLight
        ? const [Color(0xFF0B5F66), Color(0xFF0D9488), Color(0xFF2DD4BF)]
        : const [Color(0xFF5EEAD4), Color(0xFF14B8A6), Color(0xFF0D7B7D)];
    const waveWidths = <double>[3.4, 2.7, 2.0];

    for (var i = 0; i < 3; i++) {
      final op = waveOpacities[i].clamp(0.0, 1.0);
      if (op <= 0.001) continue;
      canvas.save();
      canvas.translate(waveOffsetsX[i], 0);
      final color = AzadiTowerRenderer.adjustBrightness(
        waveColors[i],
        waveBrightness[i],
      ).withValues(alpha: op);
      canvas.drawPath(
        AzadiWordmarkVector.signalWaves[i],
        _aaPaint()
          ..color = color
          ..strokeWidth = waveWidths[i]
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant AzadiWordmarkPainter oldDelegate) {
    if (oldDelegate.isLight != isLight ||
        oldDelegate.drawLetters != drawLetters ||
        oldDelegate.drawWaves != drawWaves) {
      return true;
    }
    if (!drawWaves) return false;
    for (var i = 0; i < 3; i++) {
      if (oldDelegate.waveOpacities[i] != waveOpacities[i] ||
          oldDelegate.waveOffsetsX[i] != waveOffsetsX[i] ||
          oldDelegate.waveBrightness[i] != waveBrightness[i]) {
        return true;
      }
    }
    return false;
  }
}

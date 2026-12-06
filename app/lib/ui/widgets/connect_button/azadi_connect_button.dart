import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/vpn/vpn_state.dart';
import '../../shared/azadi_tower_painter.dart';
import '../../shared/azadi_tower_vector.dart';

/// Locked 4-state Squircle Azadi Tower Connect Button matching
/// `docs/02-visual-identity.md` Section 8 and
/// `assets/azadi-connect-button-studio.html`.
///
/// Always renders strictly the Squircle geometry (`rx="112"` on `512x512`).
/// Honors OS `prefers-reduced-motion` (`MediaQuery.disableAnimationsOf`).
class AzadiConnectButton extends StatefulWidget {
  const AzadiConnectButton({
    super.key,
    required this.status,
    required this.transitionSeq,
    required this.onPressed,
    required this.semanticLabel,
    this.semanticHint,
    this.stageSize = 310.0,
  });

  final VpnConnectionStatus status;
  final int transitionSeq;
  final VoidCallback onPressed;
  final String semanticLabel;
  final String? semanticHint;
  final double stageSize;

  @override
  State<AzadiConnectButton> createState() => _AzadiConnectButtonState();
}

class _AzadiConnectButtonState extends State<AzadiConnectButton>
    with TickerProviderStateMixin {
  // Elapsed continuous clock driving looping state choreographies smoothly.
  late final AnimationController _loopClock;

  // 450ms cross-state color transition.
  late final AnimationController _colorCtrl;
  AzadiTowerPalette _fromPalette = AzadiTowerPalette.idle;
  AzadiTowerPalette _toPalette = AzadiTowerPalette.idle;

  // 900ms one-shot transition effects (springLock, borderLockIn, extConfirm, appleShake).
  late final AnimationController _burstCtrl;

  // Tactile hover / press state (animated via GPU AnimatedScale).
  bool _isPressed = false;
  bool _isHovered = false;
  bool _isFocused = false;
  bool _reduceMotion = false;
  bool _tickersEnabled = true;

  @override
  void initState() {
    super.initState();
    _fromPalette = AzadiTowerPalette.forStatus(widget.status);
    _toPalette = _fromPalette;

    _loopClock = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    );
    _colorCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
      value: 1.0,
    );
    _burstCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      value: 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final tickersEnabled = TickerMode.valuesOf(context).enabled;
    if (disableAnimations != _reduceMotion ||
        tickersEnabled != _tickersEnabled) {
      _reduceMotion = disableAnimations;
      _tickersEnabled = tickersEnabled;
    }
    _syncLoopClock();
  }

  @override
  void didUpdateWidget(covariant AzadiConnectButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status ||
        oldWidget.transitionSeq != widget.transitionSeq) {
      _fromPalette = AzadiTowerPalette.lerp(
        _fromPalette,
        _toPalette,
        _colorCtrl.value,
      );
      _toPalette = AzadiTowerPalette.forStatus(widget.status);
      _colorCtrl.duration =
          Duration(milliseconds: _reduceMotion ? 150 : 450);
      _colorCtrl.forward(from: 0.0);

      if (!_reduceMotion &&
          (widget.status == VpnConnectionStatus.connected ||
              widget.status == VpnConnectionStatus.error)) {
        _burstCtrl.forward(from: 0.0);
      } else {
        _burstCtrl.value = 1.0;
      }
      _syncLoopClock();
    }
  }

  void _syncLoopClock() {
    final shouldLoop = !_reduceMotion &&
        _tickersEnabled &&
        widget.status == VpnConnectionStatus.connecting;
    if (shouldLoop) {
      if (!_loopClock.isAnimating) {
        _loopClock.repeat();
      }
    } else {
      if (_loopClock.isAnimating) {
        _loopClock.stop();
      }
      if (widget.status != VpnConnectionStatus.connecting) {
        _loopClock.value = 0.0;
      }
      if (_reduceMotion) {
        _burstCtrl.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _loopClock.dispose();
    _colorCtrl.dispose();
    _burstCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final buttonSize = widget.stageSize * (214.0 / 310.0);
    final stageRadius = widget.stageSize * (310.0 / 310.0);

    return Semantics(
      button: true,
      label: widget.semanticLabel,
      hint: widget.semanticHint,
      onTap: widget.onPressed,
      child: FocusableActionDetector(
        onShowHoverHighlight: (hovered) {
          if (_isHovered != hovered) {
            setState(() => _isHovered = hovered);
          }
        },
        onShowFocusHighlight: (focused) {
          if (_isFocused != focused) {
            setState(() => _isFocused = focused);
          }
        },
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed();
              return null;
            },
          ),
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) {
              if (!_isPressed) {
                setState(() => _isPressed = true);
              }
            },
            onTapCancel: () {
              if (_isPressed) {
                setState(() => _isPressed = false);
              }
            },
            onTapUp: (_) {
              if (_isPressed) {
                setState(() => _isPressed = false);
              }
              widget.onPressed();
            },
            child: SizedBox(
              width: stageRadius,
              height: stageRadius,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  // Soft 8-stop circular RadialGradient breathing aura (340–360px)
                  // cached inside RepaintBoundary and animated via GPU scale/opacity.
                  _CircularBreathingAura(
                    status: widget.status,
                    isLight: isLight,
                    stageSize: stageRadius,
                    reduceMotion: _reduceMotion,
                    loopClock: _loopClock,
                  ),
                  AnimatedBuilder(
                    animation: Listenable.merge(<Listenable>[
                      _loopClock,
                      _burstCtrl,
                    ]),
                    builder: (context, _) {
                      final elapsedSec =
                          (_loopClock.lastElapsedDuration?.inMicroseconds ?? 0) /
                              1000000.0;
                      final burstMs =
                          _reduceMotion ? 900.0 : _burstCtrl.value * 900.0;
                      return CustomPaint(
                        size: Size.square(stageRadius),
                        painter: _ExteriorRingsPainter(
                          status: widget.status,
                          isLight: isLight,
                          isHovered: _isHovered,
                          reduceMotion: _reduceMotion,
                          elapsedSec: elapsedSec,
                          burstMs: burstMs,
                        ),
                      );
                    },
                  ),
                  AnimatedScale(
                    scale: _isPressed ? 0.965 : (_isHovered ? 1.04 : 1.0),
                    duration: Duration(
                      milliseconds: _reduceMotion ? 0 : (_isPressed ? 90 : 180),
                    ),
                    curve: Curves.easeOutCubic,
                    filterQuality: FilterQuality.medium,
                    child: AnimatedBuilder(
                      animation: Listenable.merge(<Listenable>[
                        _colorCtrl,
                        _burstCtrl,
                      ]),
                      builder: (context, staticLayer) {
                        final isSteadyStatic = _colorCtrl.isCompleted &&
                            (_reduceMotion ||
                                (widget.status !=
                                        VpnConnectionStatus.connecting &&
                                    _burstCtrl.isCompleted));
                        if (isSteadyStatic) {
                          return staticLayer!;
                        }
                        final useStaticConnectedUnderlay =
                            _colorCtrl.isCompleted &&
                                _burstCtrl.isCompleted &&
                                widget.status ==
                                    VpnConnectionStatus.connected;
                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            if (useStaticConnectedUnderlay) staticLayer!,
                            AnimatedBuilder(
                              animation: _loopClock,
                              builder: (context, _) {
                                final elapsedSec =
                                    (_loopClock.lastElapsedDuration
                                                ?.inMicroseconds ??
                                            0) /
                                        1000000.0;
                                final colorT = Curves.easeInOut
                                    .transform(_colorCtrl.value);
                                final palette = AzadiTowerPalette.lerp(
                                  _fromPalette,
                                  _toPalette,
                                  colorT,
                                );
                                final burstMs = _reduceMotion
                                    ? 900.0
                                    : _burstCtrl.value * 900.0;

                                return CustomPaint(
                                  size: Size.square(stageRadius),
                                  painter: _ConnectButtonBodyPainter(
                                    status: widget.status,
                                    isLight: isLight,
                                    isHovered: _isHovered,
                                    isFocused: _isFocused,
                                    reduceMotion: _reduceMotion,
                                    elapsedSec: elapsedSec,
                                    burstMs: burstMs,
                                    buttonSize: buttonSize,
                                    palette: palette,
                                    connectedOverlayOnly:
                                        useStaticConnectedUnderlay,
                                  ),
                                );
                              },
                            ),
                          ],
                        );
                      },
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: Size.square(stageRadius),
                          painter: _StaticTowerButtonPainter(
                            status: widget.status,
                            isLight: isLight,
                            isHovered: _isHovered,
                            isFocused: _isFocused,
                            buttonSize: buttonSize,
                            palette: _toPalette,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Paint _aaPaint() => Paint()
  ..isAntiAlias = true
  ..filterQuality = FilterQuality.high;

class _ExteriorRingsPainter extends CustomPainter {
  const _ExteriorRingsPainter({
    required this.status,
    required this.isLight,
    required this.isHovered,
    required this.reduceMotion,
    required this.elapsedSec,
    required this.burstMs,
  });

  final VpnConnectionStatus status;
  final bool isLight;
  final bool isHovered;
  final bool reduceMotion;
  final double elapsedSec;
  final double burstMs;

  static const Cubic _rippleCurve = Cubic(0.16, 1.0, 0.30, 1.0);
  static final Map<String, Path> _dashedRRectCache = <String, Path>{};

  @override
  void paint(Canvas canvas, Size size) {
    final stageScale = size.width / 310.0;
    canvas.save();
    canvas.scale(stageScale, stageScale);
    _paintExteriorRings(canvas);
    canvas.restore();
  }

  void _paintExteriorRings(Canvas canvas) {
    const outerRect = Rect.fromLTWH(33, 33, 244, 244);
    final outerRRect = RRect.fromRectAndRadius(outerRect, const Radius.circular(60));
    const innerWaveRect = Rect.fromLTWH(47, 47, 216, 216);

    switch (status) {
      case VpnConnectionStatus.idle:
        final color = isHovered
            ? const Color(0xFF2DD4BF).withValues(alpha: 0.55)
            : const Color(0xFF64748B).withValues(alpha: 0.26);
        _drawDashedRRect(
          canvas,
          outerRRect,
          dashLength: 2,
          gapLength: 5,
          paint: _aaPaint()
            ..color = color
            ..strokeWidth = 1.5
            ..style = PaintingStyle.stroke,
        );
      case VpnConnectionStatus.connecting:
        canvas.drawRRect(
          outerRRect,
          _aaPaint()
            ..color = const Color(0xFFFBBF24).withValues(alpha: 0.32)
            ..strokeWidth = 1.5
            ..style = PaintingStyle.stroke,
        );
        if (!reduceMotion) {
          for (final delay in const [0.0, 1.0]) {
            final t = ((elapsedSec + delay) % 2.0) / 2.0;
            final e = _rippleCurve.transform(t);
            final s = lerpDouble(0.98, 1.26, e)!;
            final op = lerpDouble(0.70, 0.0, e)!;
            final sw = lerpDouble(3.0, 1.0, e)!;
            _drawScaledRRect(
              canvas,
              innerWaveRect,
              49,
              s,
              _aaPaint()
                ..color = const Color(0xFFF59E0B).withValues(alpha: op)
                ..strokeWidth = sw
                ..style = PaintingStyle.stroke,
            );
          }
        }
      case VpnConnectionStatus.connected:
        final ringWave = reduceMotion ? 0.5 : _ConnectStageMath.sine01(elapsedSec, 4.2);
        final ringBaseOp = isLight ? 0.42 : 0.36;
        final ringOp = ringBaseOp * (lerpDouble(0.24, 0.48, ringWave)! / 0.36);
        final ringScale = lerpDouble(1.0, 1.02, ringWave)!;
        final ringColor =
            isLight ? const Color(0xFF0D9488) : const Color(0xFF2DD4BF);
        _drawScaledRRect(
          canvas,
          outerRect,
          60,
          ringScale,
          _aaPaint()
            ..color = ringColor.withValues(alpha: ringOp.clamp(0.0, 1.0))
            ..strokeWidth = 1.8
            ..style = PaintingStyle.stroke,
        );

        // One-shot confirmation shockwave (0..900ms)
        if (!reduceMotion && burstMs < 900.0) {
          final e = _rippleCurve.transform((burstMs / 900.0).clamp(0.0, 1.0));
          final s = lerpDouble(0.98, 1.28, e)!;
          final op = lerpDouble(0.92, 0.0, e)!;
          final sw = lerpDouble(4.5, 1.0, e)!;
          _drawScaledRRect(
            canvas,
            innerWaveRect,
            49,
            s,
            _aaPaint()
              ..color = const Color(0xFF2DD4BF).withValues(alpha: op)
              ..strokeWidth = sw
              ..style = PaintingStyle.stroke,
          );
        }
      case VpnConnectionStatus.error:
        final beat = reduceMotion
            ? (opacity: 1.0, brightness: 1.0)
            : _ConnectStageMath.errorHeartbeat(elapsedSec);
        _drawDashedRRect(
          canvas,
          outerRRect,
          dashLength: 6,
          gapLength: 5,
          paint: _aaPaint()
            ..color =
                const Color(0xFFEF4444).withValues(alpha: 0.65 * beat.opacity)
            ..strokeWidth = 2.0
            ..style = PaintingStyle.stroke,
        );
        // One-shot error shockwave (0..750ms)
        if (!reduceMotion && burstMs < 750.0) {
          final e = Curves.easeOut.transform((burstMs / 750.0).clamp(0.0, 1.0));
          final s = lerpDouble(0.98, 1.20, e)!;
          final op = lerpDouble(0.88, 0.0, e)!;
          final sw = lerpDouble(4.0, 1.0, e)!;
          _drawScaledRRect(
            canvas,
            innerWaveRect,
            49,
            s,
            _aaPaint()
              ..color = const Color(0xFFEF4444).withValues(alpha: op)
              ..strokeWidth = sw
              ..style = PaintingStyle.stroke,
          );
        }
    }
  }

  static void _drawScaledRRect(
    Canvas canvas,
    Rect baseRect,
    double radius,
    double scale,
    Paint paint,
  ) {
    final c = baseRect.center;
    final rect = Rect.fromCenter(
      center: c,
      width: baseRect.width * scale,
      height: baseRect.height * scale,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius * scale)),
      paint,
    );
  }

  static void _drawDashedRRect(
    Canvas canvas,
    RRect rrect, {
    required double dashLength,
    required double gapLength,
    required Paint paint,
  }) {
    final cacheKey =
        '${rrect.left.toStringAsFixed(1)}_${rrect.width.toStringAsFixed(1)}_${rrect.tlRadiusX.toStringAsFixed(1)}_${dashLength.toStringAsFixed(1)}_${gapLength.toStringAsFixed(1)}';
    var dashed = _dashedRRectCache[cacheKey];
    if (dashed == null) {
      dashed = Path();
      final source = Path()..addRRect(rrect);
      for (final metric in source.computeMetrics()) {
        var dist = 0.0;
        while (dist < metric.length) {
          final next = math.min(dist + dashLength, metric.length);
          dashed.addPath(metric.extractPath(dist, next), Offset.zero);
          dist += dashLength + gapLength;
        }
      }
      _dashedRRectCache[cacheKey] = dashed;
    }
    canvas.drawPath(dashed, paint);
  }

  @override
  bool shouldRepaint(covariant _ExteriorRingsPainter oldDelegate) {
    return oldDelegate.status != status ||
        oldDelegate.isLight != isLight ||
        oldDelegate.isHovered != isHovered ||
        oldDelegate.reduceMotion != reduceMotion ||
        oldDelegate.elapsedSec != elapsedSec ||
        oldDelegate.burstMs != burstMs;
  }
}

class _ConnectButtonBodyPainter extends CustomPainter {
  const _ConnectButtonBodyPainter({
    required this.status,
    required this.isLight,
    required this.isHovered,
    required this.isFocused,
    required this.reduceMotion,
    required this.elapsedSec,
    required this.burstMs,
    required this.buttonSize,
    required this.palette,
    this.connectedOverlayOnly = false,
  });

  final VpnConnectionStatus status;
  final bool isLight;
  final bool isHovered;
  final bool isFocused;
  final bool reduceMotion;
  final double elapsedSec;
  final double burstMs;
  final double buttonSize;
  final AzadiTowerPalette palette;
  final bool connectedOverlayOnly;

  static const Cubic _easeOutExpo = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Cubic _shakeCurve = Cubic(0.36, 0.07, 0.19, 0.97);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final stageScale = size.width / 310.0;
    final btnRect = Rect.fromCenter(
      center: center,
      width: buttonSize,
      height: buttonSize,
    );

    if (connectedOverlayOnly) {
      final frame = _buildTowerFrame();
      final sx = btnRect.width / 512.0;
      final sy = btnRect.height / 512.0;
      canvas.save();
      canvas.translate(btnRect.left, btnRect.top);
      canvas.scale(sx, sy);
      canvas.save();
      canvas.clipPath(AzadiTowerVector.tunnelClip, doAntiAlias: true);
      AzadiTowerRenderer.paintSkyBackground(
        canvas,
        frame.palette,
        frame.glowOpacity,
      );
      AzadiTowerRenderer.paintTunnelAndHorizon(canvas, frame);
      canvas.restore();
      AzadiTowerRenderer.paintWingPulse(canvas, frame);
      AzadiTowerRenderer.paintCrownAndRibs(
        canvas,
        frame,
        paintBaseRibs: false,
      );
      canvas.restore();
      return;
    }

    // Ambient elevation shadow matching drop-shadow(0 16px 32px ...)
    final baseShadowColor =
        isLight ? const Color(0xFF090E1C) : const Color(0xFF020617);
    final baseShadowAlpha = isLight ? 0.20 : 0.46;
    final shadowBaseOffset = Offset(0, (isLight ? 12 : 14) * stageScale);
    final baseCornerRadius = buttonSize * (112.0 / 512.0);
    // Soft shader-free 3-layer elevation shadow (avoids MaskFilter.blur shader stalls).
    for (int i = 2; i >= 0; i--) {
      final spread = (4.0 + i * 5.0) * stageScale;
      final layerAlpha = baseShadowAlpha * (0.42 - i * 0.13);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          btnRect.shift(shadowBaseOffset + Offset(0, i * 2.5 * stageScale)).inflate(spread),
          Radius.circular(baseCornerRadius + spread * 0.55),
        ),
        _aaPaint()..color = baseShadowColor.withValues(alpha: layerAlpha),
      );
    }

    if (isFocused) {
      final focusRRect = RRect.fromRectAndRadius(
        btnRect.inflate(4.0 * stageScale),
        Radius.circular(buttonSize * (112.0 / 512.0) + 4.0 * stageScale),
      );
      canvas.drawRRect(
        focusRRect,
        _aaPaint()
          ..color = const Color(0xFF2DD4BF).withValues(alpha: 0.60)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0 * stageScale,
      );
    }

    canvas.save();
    canvas.translate(btnRect.left, btnRect.top);
    AzadiTowerRenderer.paint(
      canvas,
      btnRect.size,
      _buildTowerFrame(),
    );
    canvas.restore();
  }

  AzadiTowerFrame _buildTowerFrame() {
    var glowOpacity = 1.0;
    final tScale = List<double>.filled(6, 1.0);
    final tBright = List<double>.filled(6, 1.0);
    final cBright = List<double>.filled(5, 1.0);
    final cOp = List<double>.filled(5, 1.0);
    var horizonScaleX = 1.0;
    var horizonOp = 1.0;
    var monumentScale = 1.0;
    var monumentOffsetX = 0.0;
    double? ribPulseStart;
    double? ribPulseEnd;
    var ribPulseOp = 0.0;
    double? wingPulseStart;
    double? wingPulseEnd;
    var wingPulseOp = 0.0;
    double? comet1Start;
    double? comet2Start;
    var sealProgress = 0.0;
    var sealOp = 0.0;
    var sealColor = const Color(0xFF2DD4BF);
    Color? rimOverrideColor;
    double? rimOverrideOp;

    switch (status) {
      case VpnConnectionStatus.idle:
        glowOpacity = reduceMotion
            ? 1.0
            : lerpDouble(0.74, 1.0, _ConnectStageMath.sine01(elapsedSec, 5.5))!;
        if (isHovered) {
          rimOverrideColor = const Color(0xFF5EEAD4);
          rimOverrideOp = 0.55;
        }
      case VpnConnectionStatus.connecting:
        if (!reduceMotion) {
          // Tunnel 6-step staggered cascade (1.35s, delay 0.12s per step)
          for (var i = 0; i < 6; i++) {
            final phase = ((elapsedSec - i * 0.12) % 1.35 + 1.35) % 1.35 / 1.35;
            if (phase < 0.40) {
              final k = Curves.easeInOut.transform(phase / 0.40);
              tBright[i] = lerpDouble(0.90, 1.38, k)!;
              tScale[i] = lerpDouble(1.0, 1.028, k)!;
            } else if (phase < 0.75) {
              final k = Curves.easeInOut.transform((phase - 0.40) / 0.35);
              tBright[i] = lerpDouble(1.38, 0.95, k)!;
              tScale[i] = lerpDouble(1.028, 1.0, k)!;
            } else {
              final k = Curves.easeInOut.transform((phase - 0.75) / 0.25);
              tBright[i] = lerpDouble(0.95, 0.90, k)!;
            }
          }

          // Crown 5 windows pulsing center-outward (cw3=0, cw2/4=0.18, cw1/5=0.36)
          const crownDelays = <double>[0.36, 0.18, 0.0, 0.18, 0.36];
          for (var i = 0; i < 5; i++) {
            final phase =
                ((elapsedSec - crownDelays[i]) % 1.35 + 1.35) % 1.35 / 1.35;
            final k = phase < 0.45
                ? Curves.easeInOut.transform(phase / 0.45)
                : 1.0 - Curves.easeInOut.transform((phase - 0.45) / 0.55);
            cOp[i] = lerpDouble(0.45, 1.0, k)!;
            cBright[i] = lerpDouble(0.90, 1.60, k)!;
          }

          // Horizon pulse (1.35s)
          final hWave = _ConnectStageMath.sine01(elapsedSec, 1.35);
          horizonScaleX = lerpDouble(0.88, 1.08, hWave)!;
          horizonOp = lerpDouble(0.42, 0.92, hWave)!;

          // Leg ribs climb (1.2s, length 38% climbing from bottom to top)
          final rPhase = (elapsedSec % 1.2) / 1.2;
          final rEased = Curves.easeOut.transform(rPhase);
          ribPulseEnd = lerpDouble(0.0, 1.32, rEased)!;
          ribPulseStart = ribPulseEnd - 0.38;
          ribPulseOp = rPhase < 0.18
              ? (rPhase / 0.18)
              : (rPhase > 0.82 ? ((1.0 - rPhase) / 0.18) : 1.0);

          // Wing ribs climb delayed 0.25s
          final wPhase = (((elapsedSec - 0.25) % 1.2) + 1.2) % 1.2 / 1.2;
          final wEased = Curves.easeOut.transform(wPhase);
          wingPulseEnd = lerpDouble(0.0, 1.32, wEased)!;
          wingPulseStart = wingPulseEnd - 0.35;
          wingPulseOp = wPhase < 0.18
              ? (wPhase / 0.18)
              : (wPhase > 0.82 ? ((1.0 - wPhase) / 0.18) : 1.0);

          // Dual orbiting border comets (1.6s linear)
          final orbit = (elapsedSec % 1.6) / 1.6;
          comet1Start = orbit;
          comet2Start = (orbit + 0.50) % 1.0;
        }
      case VpnConnectionStatus.connected:
        if (!reduceMotion) {
          glowOpacity =
              lerpDouble(0.74, 1.0, _ConnectStageMath.sine01(elapsedSec, 3.8))!;

          // 3.8s connected tunnel wave (stagger 0.17s) + one-shot t6 bloom
          for (var i = 0; i < 6; i++) {
            final phase =
                ((elapsedSec - i * 0.17) % 3.8 + 3.8) % 3.8 / 3.8;
            if (phase < 0.22) {
              final k = Curves.easeInOut.transform(phase / 0.22);
              tBright[i] = lerpDouble(0.96, 1.32, k)!;
              tScale[i] = lerpDouble(1.0, 1.014, k)!;
            } else if (phase < 0.46) {
              final k = Curves.easeInOut.transform((phase - 0.22) / 0.24);
              tBright[i] = lerpDouble(1.32, 0.98, k)!;
              tScale[i] = lerpDouble(1.014, 1.0, k)!;
            } else {
              tBright[i] = 0.97;
            }
          }
          if (burstMs < 850.0) {
            final bPhase = burstMs / 850.0;
            final bloom = bPhase < 0.40
                ? lerpDouble(1.0, 1.45, bPhase / 0.40)!
                : lerpDouble(1.45, 1.0, (bPhase - 0.40) / 0.60)!;
            tBright[5] = math.max(tBright[5], bloom);
          }

          // Connected leg & wing gentle glide (3.8s)
          final legPhase = (((elapsedSec - 0.25) % 3.8) + 3.8) % 3.8 / 3.8;
          if (legPhase < 0.58) {
            final g = _easeOutExpo.transform(legPhase / 0.58);
            ribPulseEnd = lerpDouble(0.0, 1.26, g)!;
            ribPulseStart = ribPulseEnd - 0.26;
            ribPulseOp = legPhase < 0.10
                ? lerpDouble(0.0, 0.85, legPhase / 0.10)!
                : (legPhase < 0.44
                    ? 0.88
                    : lerpDouble(0.88, 0.0, (legPhase - 0.44) / 0.14)!);
          }
          final wPhase = (((elapsedSec - 0.55) % 3.8) + 3.8) % 3.8 / 3.8;
          if (wPhase < 0.58) {
            final g = _easeOutExpo.transform(wPhase / 0.58);
            wingPulseEnd = lerpDouble(0.0, 1.24, g)!;
            wingPulseStart = wingPulseEnd - 0.24;
            wingPulseOp = wPhase < 0.10
                ? lerpDouble(0.0, 0.85, wPhase / 0.10)!
                : (wPhase < 0.44
                    ? 0.88
                    : lerpDouble(0.88, 0.0, (wPhase - 0.44) / 0.14)!);
          }

          // Crown wave (1.05s, 1.23s, 1.41s inside 3.8s cycle)
          const cDelays = <double>[1.41, 1.23, 1.05, 1.23, 1.41];
          for (var i = 0; i < 5; i++) {
            final phase =
                ((elapsedSec - cDelays[i]) % 3.8 + 3.8) % 3.8 / 3.8;
            if (phase < 0.20) {
              final k = phase / 0.20;
              cOp[i] = lerpDouble(0.82, 1.0, k)!;
              cBright[i] = lerpDouble(0.96, 1.52, k)!;
            } else if (phase < 0.44) {
              final k = (phase - 0.20) / 0.24;
              cOp[i] = lerpDouble(1.0, 0.86, k)!;
              cBright[i] = lerpDouble(1.52, 1.0, k)!;
            } else {
              cOp[i] = 0.84;
            }
          }

          final hWave = _ConnectStageMath.sine01(elapsedSec, 3.8);
          horizonScaleX = lerpDouble(0.88, 1.08, hWave)!;
          horizonOp = lerpDouble(0.42, 0.92, hWave)!;

          // Spring lock (0..600ms)
          if (burstMs < 600.0) {
            final k = _easeOutExpo.transform((burstMs / 600.0).clamp(0.0, 1.0));
            if (k < 0.45) {
              monumentScale = lerpDouble(0.975, 1.032, k / 0.45)!;
            } else if (k < 0.75) {
              monumentScale = lerpDouble(1.032, 0.992, (k - 0.45) / 0.30)!;
            } else {
              monumentScale = lerpDouble(0.992, 1.0, (k - 0.75) / 0.25)!;
            }
          }

          // Border lock-in seal (0..720ms)
          final sealT = _easeOutExpo.transform((burstMs / 720.0).clamp(0.0, 1.0));
          sealProgress = lerpDouble(0.22, 1.0, sealT)!;
          sealOp = lerpDouble(1.0, 0.68, sealT)!;
          sealColor = const Color(0xFF2DD4BF);
        } else {
          sealProgress = 1.0;
          sealOp = 0.68;
          sealColor = const Color(0xFF2DD4BF);
        }
      case VpnConnectionStatus.error:
        sealColor = const Color(0xFFEF4444);
        sealProgress = 1.0;
        if (!reduceMotion) {
          // Apple-style horizontal shake (0..480ms)
          if (burstMs < 480.0) {
            final k = _shakeCurve.transform((burstMs / 480.0).clamp(0.0, 1.0));
            monumentOffsetX = _sampleShake(k) * (512.0 / 214.0);
          }
          final beat = _ConnectStageMath.errorHeartbeat(elapsedSec);
          tBright[4] = beat.brightness;
          tBright[5] = beat.brightness;
          for (var i = 0; i < 5; i++) {
            cOp[i] = beat.opacity;
            cBright[i] = beat.brightness;
          }
          sealOp = 0.85 * beat.opacity;
        } else {
          sealOp = 0.85;
        }
    }

    return AzadiTowerFrame(
      palette: palette,
      glowOpacity: glowOpacity,
      tunnelBrightness: tBright,
      tunnelScales: tScale,
      crownBrightness: cBright,
      crownOpacities: cOp,
      horizonScaleX: horizonScaleX,
      horizonOpacity: horizonOp,
      monumentScale: monumentScale,
      monumentOffsetX: monumentOffsetX,
      ribPulseStart: ribPulseStart,
      ribPulseEnd: ribPulseEnd,
      ribPulseOpacity: ribPulseOp,
      wingPulseStart: wingPulseStart,
      wingPulseEnd: wingPulseEnd,
      wingPulseOpacity: wingPulseOp,
      comet1Start: comet1Start,
      comet2Start: comet2Start,
      borderSealProgress: sealProgress,
      borderSealOpacity: sealOp,
      borderSealColor: sealColor,
      rimOverrideColor: rimOverrideColor,
      rimOverrideOpacity: rimOverrideOp,
    );
  }

  static double _sampleShake(double t) {
    const stops = <double>[0.0, 0.14, 0.30, 0.46, 0.62, 0.78, 0.90, 1.0];
    const offsets = <double>[0.0, -11.0, 10.0, -7.0, 6.0, -3.0, 2.0, 0.0];
    for (var i = 0; i < stops.length - 1; i++) {
      if (t <= stops[i + 1]) {
        final localT = (t - stops[i]) / (stops[i + 1] - stops[i]);
        return lerpDouble(offsets[i], offsets[i + 1], localT)!;
      }
    }
    return 0.0;
  }

  @override
  bool shouldRepaint(covariant _ConnectButtonBodyPainter oldDelegate) => true;
}

class _StaticTowerButtonPainter extends CustomPainter {
  const _StaticTowerButtonPainter({
    required this.status,
    required this.isLight,
    required this.isHovered,
    required this.isFocused,
    required this.buttonSize,
    required this.palette,
  });

  final VpnConnectionStatus status;
  final bool isLight;
  final bool isHovered;
  final bool isFocused;
  final double buttonSize;
  final AzadiTowerPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final bodyPainter = _ConnectButtonBodyPainter(
      status: status,
      isLight: isLight,
      isHovered: isHovered,
      isFocused: isFocused,
      reduceMotion: true,
      elapsedSec: 0.0,
      burstMs: 900.0,
      buttonSize: buttonSize,
      palette: palette,
    );
    bodyPainter.paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _StaticTowerButtonPainter oldDelegate) {
    return oldDelegate.status != status ||
        oldDelegate.isLight != isLight ||
        oldDelegate.isHovered != isHovered ||
        oldDelegate.isFocused != isFocused ||
        oldDelegate.buttonSize != buttonSize ||
        !identical(oldDelegate.palette, palette);
  }
}

abstract final class _ConnectStageMath {
  static double sine01(double elapsedSec, double periodSec) {
    final rad = (elapsedSec / periodSec) * math.pi * 2.0;
    return 0.5 - 0.5 * math.cos(rad);
  }

  static ({double opacity, double brightness}) errorHeartbeat(
    double elapsedSec,
  ) {
    final p = (elapsedSec % 1.8) / 1.8;
    if (p < 0.25) {
      final k = p / 0.25;
      return (
        opacity: lerpDouble(0.65, 1.0, k)!,
        brightness: lerpDouble(0.95, 1.42, k)!,
      );
    }
    if (p < 0.45) {
      final k = (p - 0.25) / 0.20;
      return (
        opacity: lerpDouble(1.0, 0.75, k)!,
        brightness: lerpDouble(1.42, 1.0, k)!,
      );
    }
    if (p < 0.65) {
      final k = (p - 0.45) / 0.20;
      return (
        opacity: lerpDouble(0.75, 1.0, k)!,
        brightness: lerpDouble(1.0, 1.32, k)!,
      );
    }
    final k = (p - 0.65) / 0.35;
    return (
      opacity: lerpDouble(1.0, 0.65, k)!,
      brightness: lerpDouble(1.32, 0.95, k)!,
    );
  }
}

class _CircularBreathingAura extends StatelessWidget {
  const _CircularBreathingAura({
    required this.status,
    required this.isLight,
    required this.stageSize,
    required this.reduceMotion,
    required this.loopClock,
  });

  final VpnConnectionStatus status;
  final bool isLight;
  final double stageSize;
  final bool reduceMotion;
  final AnimationController loopClock;

  static double _sine01(double elapsedSec, double periodSec) {
    final rad = (elapsedSec / periodSec) * math.pi * 2.0 - math.pi / 2.0;
    return (math.sin(rad) + 1.0) * 0.5;
  }

  @override
  Widget build(BuildContext context) {
    // 340px–360px circular glow footprint on standard desktop stage (224px -> 350px)
    // tapering cleanly to true transparent 0.0 without visible edge rings.
    final double auraDiameter = stageSize >= 160.0
        ? (350.0 * (stageSize / 224.0)).clamp(340.0, 360.0)
        : stageSize * 1.56;

    final (coreColor, midColor, outerColor) = switch (status) {
      VpnConnectionStatus.idle => (
          isLight ? const Color(0xFF2B549C) : const Color(0xFF3B66B0),
          isLight ? const Color(0xFF1E3A6D) : const Color(0xFF23427A),
          const Color(0xFF1A294B),
        ),
      VpnConnectionStatus.connecting => (
          const Color(0xFFF59E0B),
          const Color(0xFFD97706),
          const Color(0xFFB45309),
        ),
      VpnConnectionStatus.connected => (
          isLight ? const Color(0xFF0F766E) : const Color(0xFF2DD4BF),
          const Color(0xFF14B8A6),
          const Color(0xFF0D9488),
        ),
      VpnConnectionStatus.error => (
          const Color(0xFFEF4444),
          const Color(0xFFDC2626),
          const Color(0xFF991B1B),
        ),
    };

    // 8-stop smooth Gaussian/exponential falloff reaching exact 0.0 alpha at 1.0.
    final Widget staticAuraDisc = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            stops: const [0.0, 0.22, 0.36, 0.50, 0.64, 0.78, 0.90, 1.0],
            colors: [
              coreColor,
              coreColor.withValues(alpha: 0.88),
              midColor.withValues(alpha: 0.66),
              midColor.withValues(alpha: 0.42),
              outerColor.withValues(alpha: 0.22),
              outerColor.withValues(alpha: 0.09),
              outerColor.withValues(alpha: 0.02),
              const Color(0x00000000),
            ],
          ),
        ),
      ),
    );

    final Widget staticAura = SizedBox.square(
      dimension: auraDiameter,
      child: Transform.scale(
        scale: status == VpnConnectionStatus.connected ? 1.01 : 1.005,
        filterQuality: FilterQuality.medium,
        child: Opacity(
          opacity: switch (status) {
            VpnConnectionStatus.idle => isLight ? 0.225 : 0.27,
            VpnConnectionStatus.connected => isLight ? 0.25 : 0.29,
            VpnConnectionStatus.error => isLight ? 0.25 : 0.29,
            VpnConnectionStatus.connecting => isLight ? 0.26 : 0.295,
          },
          child: staticAuraDisc,
        ),
      ),
    );

    if (reduceMotion || status != VpnConnectionStatus.connecting) {
      return OverflowBox(
        maxWidth: auraDiameter * 1.15,
        maxHeight: auraDiameter * 1.15,
        child: staticAura,
      );
    }

    return OverflowBox(
      maxWidth: auraDiameter * 1.15,
      maxHeight: auraDiameter * 1.15,
      child: SizedBox.square(
        dimension: auraDiameter,
        child: AnimatedBuilder(
          animation: loopClock,
          builder: (context, child) {
            final elapsedSec =
                (loopClock.lastElapsedDuration?.inMicroseconds ?? 0) /
                    1000000.0;
            final wave = _sine01(elapsedSec, 1.8);
            final scale = lerpDouble(0.95, 1.09, wave)!;
            final opacity = lerpDouble(
              isLight ? 0.22 : 0.25,
              isLight ? 0.30 : 0.34,
              wave,
            )!;

            return Transform.scale(
              scale: scale,
              filterQuality: FilterQuality.medium,
              child: Opacity(
                opacity: opacity,
                child: child,
              ),
            );
          },
          child: staticAuraDisc,
        ),
      ),
    );
  }
}

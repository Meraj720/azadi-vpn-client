import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/l10n/app_localizations.dart';
import '../../platform/window/window_bridge.dart';
import '../shared/azadi_tower_painter.dart';
import '../shared/azadi_tower_vector.dart';
import '../theme/azadi_colors.dart';
import '../theme/azadi_typography.dart';

/// Locked 1.7s (1700ms) Portal Awakening Splash Screen matching
/// `docs/02-visual-identity.md` Section 9 and `assets/azadi-splash-studio.html`.
class AzadiSplashOverlay extends ConsumerStatefulWidget {
  const AzadiSplashOverlay({
    super.key,
    required this.onCompleted,
    this.onBeforeHandoff,
  });

  final Future<void> Function()? onBeforeHandoff;
  final VoidCallback onCompleted;

  @override
  ConsumerState<AzadiSplashOverlay> createState() =>
      _AzadiSplashOverlayState();
}

class _AzadiSplashOverlayState extends ConsumerState<AzadiSplashOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _timeline;
  late final AnimationController _handoff;

  bool _reduceMotion = false;
  bool _started = false;
  bool _isHandingOff = false;
  bool _settlingReveal = false;
  double? _warmupOverrideMs;
  int _warmupPumpNonce = 0;
  Timer? _reducedTimer;

  Future<void> _pumpAndWaitFrame({required int timeoutMs}) async {
    final frameDone = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!frameDone.isCompleted) frameDone.complete();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    await frameDone.future.timeout(
      Duration(milliseconds: timeoutMs),
      onTimeout: () {},
    );
  }

  static const Cubic _easeOutExpo = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Cubic _bootProgressCurve = Cubic(0.25, 0.85, 0.35, 1.0);

  @override
  void initState() {
    super.initState();
    _timeline = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    );
    _handoff = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!_started) {
      _started = true;
      _beginSequence();
    }
  }

  bool get _isLiveDesktopWindow =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.windows &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  bool get _isLiveMobile =>
      !kIsWeb &&
      defaultTargetPlatform != TargetPlatform.windows &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> _beginSequence() async {
    if (_isLiveMobile) {
      AzadiTowerVector.precomputeMetrics();
      await AzadiFontLoader.loadIfPresent();
      await ref.read(audioServiceProvider).preloadSplash();
      if (!mounted) return;
      await _pumpAndWaitFrame(timeoutMs: 120);
      if (!mounted) return;
    }
    if (_isLiveDesktopWindow) {
      // Complete font registration, static vector metric caching, and Windows
      // audio player/source warm-up while the HWND is layered at alpha=0.
      AzadiTowerVector.precomputeMetrics();
      await AzadiFontLoader.loadIfPresent();
      await ref.read(audioServiceProvider).preloadSplash();
      if (!mounted) return;

      await ref.read(windowBridgeProvider).ensureWindowVisibleForSplash();
      if (!mounted) return;

      // Dedicated 1600ms GPU render warm-up ceiling while LWA_ALPHA=0 so
      // Skia compiles gradients, signal waves, and font glyphs invisibly
      // cleanly within Win32's 1800ms safety timeout.
      final warmupClock = Stopwatch()..start();
      for (final keyMs in const <double>[1650.0, 850.0, 0.0]) {
        if (!mounted || warmupClock.elapsedMilliseconds >= 1450) break;
        setState(() {
          _warmupOverrideMs = keyMs == 0.0 ? null : keyMs;
          _warmupPumpNonce++;
        });
        await _pumpAndWaitFrame(
          timeoutMs: (1500 - warmupClock.elapsedMilliseconds).clamp(80, 900),
        );
      }
      if (!mounted) return;
      // Ensure frame 0 replaces the previous warm-up backbuffer across
      // double/triple-buffered swapchains while alpha is still 0.
      _timeline.value = 0.0;
      setState(() {
        _warmupOverrideMs = null;
        _settlingReveal = true;
      });
      for (var i = 0; i < 2; i++) {
        if (mounted) {
          setState(() => _warmupPumpNonce++);
        }
        await _pumpAndWaitFrame(timeoutMs: 140);
        if (!mounted) return;
      }

      // Reveal HWND at alpha=255 and strip WS_EX_LAYERED, then wait 3 calm
      // post-reveal frames (~48ms) so Windows DWM composition settles cleanly
      // onto the hardware swapchain before launching sound + 1700ms motion.
      await ref.read(windowBridgeProvider).revealSplashWindow();
      if (!mounted) return;
      for (var i = 0; i < 3; i++) {
        if (mounted) {
          setState(() => _warmupPumpNonce++);
        }
        await _pumpAndWaitFrame(timeoutMs: i == 0 ? 350 : 120);
        if (!mounted) return;
      }
      setState(() => _settlingReveal = false);
      await Future<void>.delayed(const Duration(milliseconds: 24));
      if (!mounted) return;
    }

    final settings = ref.read(settingsProvider);

    if (_reduceMotion) {
      ref.read(audioServiceProvider).playFireAndForget(
            AzadiSoundEffect.splash,
            settings: settings,
          );
      _timeline.value = 1.0;
      _reducedTimer = Timer(const Duration(milliseconds: 150), () {
        if (!mounted) return;
        unawaited(_runHandoff());
      });
      return;
    }

    // Launch audio and the full 1700ms timeline together after DWM stabilization.
    ref.read(audioServiceProvider).playFireAndForget(
          AzadiSoundEffect.splash,
          settings: settings,
        );
    final timelineFuture = _timeline.forward(from: 0.0);

    await timelineFuture;
    if (!mounted) return;
    if (_isLiveDesktopWindow) {
      // Brief 350ms pause at 100% progress & full wordmark before smooth handoff.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
    }
    await _runHandoff();
  }

  Future<void> _runHandoff() async {
    if (_isHandingOff || !mounted) return;
    setState(() => _isHandingOff = true);

    if (widget.onBeforeHandoff != null) {
      await widget.onBeforeHandoff!();
    }
    if (!mounted) return;

    _handoff.duration = Duration(milliseconds: _reduceMotion ? 150 : 450);
    await _handoff.forward(from: 0.0);
    if (!mounted) return;
    widget.onCompleted();
  }

  @override
  void dispose() {
    _reducedTimer?.cancel();
    _timeline.dispose();
    _handoff.dispose();
    super.dispose();
  }

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final isFloatingCard =
        _isWindows && settings.windowsSplashMode == WindowsSplashMode.floatingCard;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_timeline, _handoff]),
      builder: (context, _) {
        final ms = _warmupOverrideMs ??
            (_settlingReveal
                ? (_warmupPumpNonce.isOdd ? 0.001 : 0.0)
                : _timeline.value * 1700.0);
        final handoffT = _easeOutExpo.transform(_handoff.value);
        final fadeOut = 1.0 - handoffT;
        final scaleOut = lerpDouble(1.0, 1.04, handoffT)!;

        return Opacity(
          opacity: fadeOut.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: scaleOut,
            filterQuality: FilterQuality.high,
            child: _SplashCanvas(
              ms: ms,
              isLight: isLight,
              isWindows: _isWindows,
              isFloatingCard: isFloatingCard,
              locale: settings.locale,
              tagline: l10n.primaryTagline,
              bootStep0: _isWindows ? l10n.splashBootWin0 : l10n.splashBootAnd0,
              bootStep1: _isWindows ? l10n.splashBootWin1 : l10n.splashBootAnd1,
              bootStep2: _isWindows ? l10n.splashBootWin2 : l10n.splashBootAnd2,
              progressCurve: _bootProgressCurve,
              easeOutExpo: _easeOutExpo,
            ),
          ),
        );
      },
    );
  }
}

class _SplashCanvas extends StatelessWidget {
  const _SplashCanvas({
    required this.ms,
    required this.isLight,
    required this.isWindows,
    required this.isFloatingCard,
    required this.locale,
    required this.tagline,
    required this.bootStep0,
    required this.bootStep1,
    required this.bootStep2,
    required this.progressCurve,
    required this.easeOutExpo,
  });

  final double ms;
  final bool isLight;
  final bool isWindows;
  final bool isFloatingCard;
  final Locale locale;
  final String tagline;
  final String bootStep0;
  final String bootStep1;
  final String bootStep2;
  final Cubic progressCurve;
  final Cubic easeOutExpo;

  @override
  Widget build(BuildContext context) {
    final glowProgress = _interval(ms, 0, 750);
    final watermarkOpacity = _interval(ms, 100, 950);
    final haloState = _haloWake(ms);
    final iconSpring = _iconSpringIn(
      ms,
      seamlessMobileEntry: !isWindows,
    );
    final wordmarkT = easeOutExpo.transform(_interval(ms, 450, 620));
    final taglineOpacity = _interval(ms, 720, 550);
    final progressRaw = progressCurve.transform(_interval(ms, 180, 1450));
    final progressWidth = _sampleBootProgress(progressRaw);
    final isReady = ms >= 1580.0;
    final bootText = ms >= 1580.0
        ? bootStep2
        : (ms >= 780.0 ? bootStep1 : bootStep0);

    final iconSize = isFloatingCard ? 92.0 : (isWindows ? 132.0 : 122.0);
    final wordmarkWidth = isFloatingCard ? 226.0 : (isWindows ? 256.0 : 198.0);
    final wordmarkHeight = wordmarkWidth * (96.0 / 612.0);

    final borderRadius =
        isFloatingCard ? BorderRadius.circular(22) : BorderRadius.zero;

    final containerDecoration = BoxDecoration(
      borderRadius: borderRadius,
      border: isFloatingCard
          ? Border.all(
              color: isLight
                  ? AzadiColors.marble300
                  : AzadiColors.primary200.withValues(alpha: 0.24),
            )
          : null,
      gradient: isLight
          ? const LinearGradient(
              begin: Alignment(-0.76, -1.0),
              end: Alignment(0.76, 1.0),
              colors: [AzadiColors.marble100, AzadiColors.marble200],
            )
          : AzadiColors.heroSkyGradient,
    );

    final iconWidget = SizedBox(
      width: iconSize,
      height: iconSize,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (haloState.opacity > 0.001)
            Positioned.fill(
              left: -16,
              right: -16,
              top: -16,
              bottom: -16,
              child: Transform.scale(
                scale: haloState.scale,
                filterQuality: FilterQuality.high,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(iconSize * 0.30),
                    gradient: RadialGradient(
                      colors: isLight
                          ? [
                              AzadiColors.primary500
                                  .withValues(alpha: 0.24 * haloState.opacity),
                              const Color(0x00000000),
                            ]
                          : [
                              AzadiColors.primary400
                                  .withValues(alpha: 0.42 * haloState.opacity),
                              AzadiColors.primary500
                                  .withValues(alpha: 0.10 * haloState.opacity),
                              const Color(0x00000000),
                            ],
                      stops: isLight ? const [0.0, 0.70] : const [0.0, 0.60, 0.75],
                    ),
                  ),
                ),
              ),
            ),
          Opacity(
            opacity: iconSpring.opacity,
            child: Transform.translate(
              offset: Offset(0, iconSpring.translateY),
              child: Transform.scale(
                scale: iconSpring.scale,
                filterQuality: FilterQuality.high,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    // Soft multi-stop radial drop-shadow (shader-free alternative
                    // to Gaussian BoxShadow blur so Windows frames stay at 60fps).
                    Positioned(
                      top: isLight ? 10 : 12,
                      left: -20,
                      right: -20,
                      bottom: isLight ? -24 : -28,
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                stops: const [0.0, 0.38, 0.72, 1.0],
                                colors: [
                                  (isLight
                                          ? AzadiColors.navy900
                                          : const Color(0xFF020617))
                                      .withValues(alpha: isLight ? 0.24 : 0.52),
                                  (isLight
                                          ? AzadiColors.navy900
                                          : const Color(0xFF020617))
                                      .withValues(alpha: isLight ? 0.14 : 0.30),
                                  (isLight
                                          ? AzadiColors.navy900
                                          : const Color(0xFF020617))
                                      .withValues(alpha: isLight ? 0.04 : 0.10),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Static Hero Sky background cached once in GPU texture
                    RepaintBoundary(
                      child: CustomPaint(
                        size: Size.square(iconSize),
                        painter: const _SplashTowerSkyPainter(),
                      ),
                    ),
                    // Lightweight dynamic tunnel + horizon glow
                    CustomPaint(
                      size: Size.square(iconSize),
                      painter: _SplashTunnelHorizonPainter(
                        ms: ms,
                        easeOutExpo: easeOutExpo,
                      ),
                    ),
                    // Static marble body, wings, vault & rim cached once in GPU texture
                    RepaintBoundary(
                      child: CustomPaint(
                        size: Size.square(iconSize),
                        painter: const _SplashTowerShellPainter(),
                      ),
                    ),
                    // Lightweight dynamic 5 crown windows + 4 climbing leg ribs
                    CustomPaint(
                      size: Size.square(iconSize),
                      painter: _SplashCrownAndRibsPainter(
                        ms: ms,
                        easeOutExpo: easeOutExpo,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final waveDelays = const <double>[760, 880, 1000];
    final waveOps = <double>[];
    final waveOffs = <double>[];
    final waveBrights = <double>[];
    for (final d in waveDelays) {
      final t = easeOutExpo.transform(_interval(ms, d, 480));
      waveOps.add(t);
      waveOffs.add(lerpDouble(-4.0, 0.0, t)!);
      waveBrights.add(
        t < 0.60
            ? lerpDouble(1.0, 1.35, t / 0.60)!
            : lerpDouble(1.35, 1.0, (t - 0.60) / 0.40)!,
      );
    }

    final wordmarkBlock = Opacity(
      opacity: wordmarkT,
      child: Transform.translate(
        offset: Offset(0, lerpDouble(10.0, 0.0, wordmarkT)!),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: isFloatingCard
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Stack(
              children: [
                // Static AZADI + VPN glyphs cached once in GPU texture
                RepaintBoundary(
                  child: CustomPaint(
                    size: Size(wordmarkWidth, wordmarkHeight),
                    painter: AzadiWordmarkPainter(
                      isLight: isLight,
                      drawLetters: true,
                      drawWaves: false,
                    ),
                  ),
                ),
                // Only the 3 signal wave arcs animate during 760..1480ms
                CustomPaint(
                  size: Size(wordmarkWidth, wordmarkHeight),
                  painter: AzadiWordmarkPainter(
                    isLight: isLight,
                    waveOpacities: waveOps,
                    waveOffsetsX: waveOffs,
                    waveBrightness: waveBrights,
                    drawLetters: false,
                    drawWaves: true,
                  ),
                ),
              ],
            ),
            SizedBox(height: isFloatingCard ? 7 : 9),
            Opacity(
              opacity: taglineOpacity,
              child: Text(
                tagline,
                textAlign: isFloatingCard ? TextAlign.start : TextAlign.center,
                style: AzadiTypography.styleFor(
                  locale,
                  fontSize: isFloatingCard ? 12.5 : 13.0,
                  fontWeight: FontWeight.w500,
                  color: isLight
                      ? AzadiColors.textDarkSub
                      : AzadiColors.textLightSub,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final footerBlock = Padding(
      padding: EdgeInsets.fromLTRB(
        isFloatingCard ? 24 : 28,
        0,
        isFloatingCard ? 24 : 28,
        isFloatingCard ? 18 : 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isWindows) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _BootStatusRow(
                  dotReady: isReady,
                  isLight: isLight,
                  text: bootText,
                  locale: locale,
                ),
                const _TrustFooterMeta(),
              ],
            ),
            const SizedBox(height: 10),
            _ProgressTrack(
              progress: progressWidth,
              isLight: isLight,
            ),
          ] else ...[
            _BootStatusRow(
              dotReady: isReady,
              isLight: isLight,
              text: bootText,
              locale: locale,
            ),
            const SizedBox(height: 12),
            _ProgressTrack(
              progress: progressWidth,
              isLight: isLight,
            ),
            const SizedBox(height: 12),
            _TrustFooterMeta(isLight: isLight),
          ],
        ],
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: containerDecoration,
        clipBehavior: isFloatingCard ? Clip.antiAlias : Clip.none,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Ambient portal canvas glow (cached static layer kept mounted for zero hitching)
            Opacity(
              opacity: glowProgress,
              child: Transform.scale(
                scale: lerpDouble(0.92, 1.0, glowProgress)!,
                filterQuality: FilterQuality.high,
                child: RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: isLight
                          ? RadialGradient(
                              center: const Alignment(0.0, -0.12),
                              radius: 1.0,
                              stops: const [0.0, 0.56, 1.0],
                              colors: [
                                AzadiColors.primary500.withValues(alpha: 0.11),
                                AzadiColors.marble300.withValues(alpha: 0.30),
                                const Color(0x00FCF9F4),
                              ],
                            )
                          : const RadialGradient(
                              center: Alignment(0.0, 0.36),
                              radius: 1.0,
                              stops: [0.0, 0.55, 1.0],
                              colors: [
                                Color(0x6B0F766E),
                                Color(0x291E3A8A),
                                Color(0x00090E1C),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),

            // Architectural arch watermark lines (cached static layer kept mounted)
            Opacity(
              opacity: watermarkOpacity,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _ArchWatermarkPainter(
                    strokeColor:
                        isLight ? AzadiColors.navy900 : AzadiColors.marble100,
                  ),
                ),
              ),
            ),

            // Foreground layout
            SafeArea(
              child: Column(
                children: [
                  if (isWindows && isFloatingCard)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            'Azadi VPN',
                            style: AzadiTypography.tabularMetricsStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: (isLight
                                      ? AzadiColors.navy900
                                      : AzadiColors.marble100)
                                  .withValues(alpha: 0.72),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isFloatingCard ? 20 : 24,
                        ),
                        child: isFloatingCard
                            ? Directionality(
                                textDirection: TextDirection.ltr,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    iconWidget,
                                    const SizedBox(width: 20),
                                    Flexible(child: wordmarkBlock),
                                  ],
                                ),
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  iconWidget,
                                  const SizedBox(height: 22),
                                  wordmarkBlock,
                                ],
                              ),
                      ),
                    ),
                  ),
                  footerBlock,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static double _interval(double ms, double startMs, double durationMs) {
    return ((ms - startMs) / durationMs).clamp(0.0, 1.0);
  }

  static ({double opacity, double scale}) _haloWake(double ms) {
    final t = Cubic(0.22, 1.0, 0.36, 1.0).transform(_interval(ms, 180, 1000));
    if (t <= 0.65) {
      final k = t / 0.65;
      return (
        opacity: lerpDouble(0.0, 0.88, k)!,
        scale: lerpDouble(0.80, 1.06, k)!,
      );
    }
    final k = (t - 0.65) / 0.35;
    return (
      opacity: lerpDouble(0.88, 0.65, k)!,
      scale: lerpDouble(1.06, 1.0, k)!,
    );
  }

  static ({double opacity, double scale, double translateY}) _iconSpringIn(
    double ms, {
    bool seamlessMobileEntry = false,
  }) {
    if (seamlessMobileEntry) {
      // Android 12+ system splash already shows the centered Tower emblem right
      // before Flutter frame 1; keep it visible from 0ms with a gentle micro-settle
      // instead of fading in from 0 so there is zero OS->Flutter blink.
      final t = Cubic(0.22, 1.0, 0.36, 1.0).transform(_interval(ms, 0, 560));
      if (t < 0.65) {
        final k = t / 0.65;
        return (
          opacity: 1.0,
          scale: lerpDouble(0.95, 1.015, k)!,
          translateY: 0.0,
        );
      }
      final k = (t - 0.65) / 0.35;
      return (
        opacity: 1.0,
        scale: lerpDouble(1.015, 1.0, k)!,
        translateY: 0.0,
      );
    }
    final t = Cubic(0.22, 1.0, 0.36, 1.0).transform(_interval(ms, 80, 720));
    if (t <= 0.001) {
      return (opacity: 0.0, scale: 0.84, translateY: 14.0);
    }
    if (t < 0.58) {
      final k = t / 0.58;
      return (
        opacity: k,
        scale: lerpDouble(0.84, 1.03, k)!,
        translateY: lerpDouble(14.0, -2.0, k)!,
      );
    }
    if (t < 0.82) {
      final k = (t - 0.58) / 0.24;
      return (
        opacity: 1.0,
        scale: lerpDouble(1.03, 0.992, k)!,
        translateY: lerpDouble(-2.0, 0.0, k)!,
      );
    }
    final k = (t - 0.82) / 0.18;
    return (
      opacity: 1.0,
      scale: lerpDouble(0.992, 1.0, k)!,
      translateY: 0.0,
    );
  }

  static double _sampleBootProgress(double t) {
    if (t <= 0.35) return lerpDouble(0.0, 0.42, t / 0.35)!;
    if (t <= 0.72) return lerpDouble(0.42, 0.78, (t - 0.35) / 0.37)!;
    return lerpDouble(0.78, 1.0, (t - 0.72) / 0.28)!;
  }
}

class _SplashTowerSkyPainter extends CustomPainter {
  const _SplashTowerSkyPainter();

  @override
  void paint(Canvas canvas, Size size) {
    AzadiTowerRenderer.paintStaticCached(canvas, size, 'splash_sky', (c) {
      c.clipRRect(AzadiTowerVector.outerSquircle, doAntiAlias: true);
      AzadiTowerRenderer.paintSkyBackground(
        c,
        AzadiTowerPalette.connected,
        1.0,
      );
    });
  }

  @override
  bool shouldRepaint(covariant _SplashTowerSkyPainter oldDelegate) => false;
}

class _SplashTowerShellPainter extends CustomPainter {
  const _SplashTowerShellPainter();

  @override
  void paint(Canvas canvas, Size size) {
    AzadiTowerRenderer.paintStaticCached(canvas, size, 'splash_shell', (c) {
      const p = AzadiTowerPalette.connected;
      const frame = AzadiTowerFrame(palette: p);
      c.save();
      c.clipRRect(AzadiTowerVector.outerSquircle, doAntiAlias: true);
      AzadiTowerRenderer.paintMonumentStaticShell(c, p);
      AzadiTowerRenderer.paintMonumentVaultAndMarble(c, p);
      c.restore();
      AzadiTowerRenderer.paintRim(c, frame);
    });
  }

  @override
  bool shouldRepaint(covariant _SplashTowerShellPainter oldDelegate) => false;
}

class _SplashTunnelHorizonPainter extends CustomPainter {
  const _SplashTunnelHorizonPainter({
    required this.ms,
    required this.easeOutExpo,
  });

  final double ms;
  final Cubic easeOutExpo;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 512.0;
    final sy = size.height / 512.0;

    final hT = easeOutExpo.transform(((ms - 150) / 650).clamp(0.0, 1.0));
    final horizonScaleX = lerpDouble(0.05, 1.0, hT)!;
    final horizonOp = hT;

    final tBright = <double>[];
    final tOp = <double>[];
    for (var i = 0; i < 6; i++) {
      final start = 220.0 + i * 80.0;
      final t = ((ms - start) / 550.0).clamp(0.0, 1.0);
      tOp.add(lerpDouble(0.20, 1.0, (t / 0.55).clamp(0.0, 1.0))!);
      tBright.add(
        t < 0.55
            ? lerpDouble(0.70, 1.38, t / 0.55)!
            : lerpDouble(1.38, 1.0, (t - 0.55) / 0.45)!,
      );
    }

    canvas.save();
    canvas.scale(sx, sy);
    canvas.clipRRect(AzadiTowerVector.outerSquircle, doAntiAlias: true);
    AzadiTowerRenderer.paintTunnelAndHorizon(
      canvas,
      AzadiTowerFrame(
        palette: AzadiTowerPalette.connected,
        tunnelBrightness: tBright,
        tunnelOpacities: tOp,
        horizonScaleX: horizonScaleX,
        horizonOpacity: horizonOp,
      ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SplashTunnelHorizonPainter oldDelegate) {
    if (oldDelegate.ms >= 1200.0 && ms >= 1200.0) return false;
    return oldDelegate.ms != ms;
  }
}

class _SplashCrownAndRibsPainter extends CustomPainter {
  const _SplashCrownAndRibsPainter({
    required this.ms,
    required this.easeOutExpo,
  });

  final double ms;
  final Cubic easeOutExpo;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 512.0;
    final sy = size.height / 512.0;

    final ribDraw = easeOutExpo.transform(((ms - 300) / 720).clamp(0.0, 1.0));
    const cwStarts = <double>[680, 580, 480, 580, 680];
    final cBright = <double>[];
    final cOp = <double>[];
    for (var i = 0; i < 5; i++) {
      final t = ((ms - cwStarts[i]) / 500.0).clamp(0.0, 1.0);
      cOp.add(lerpDouble(0.25, 1.0, (t / 0.55).clamp(0.0, 1.0))!);
      cBright.add(
        t < 0.55
            ? lerpDouble(0.80, 1.55, t / 0.55)!
            : lerpDouble(1.55, 1.0, (t - 0.55) / 0.45)!,
      );
    }

    canvas.save();
    canvas.scale(sx, sy);
    canvas.clipRRect(AzadiTowerVector.outerSquircle, doAntiAlias: true);
    AzadiTowerRenderer.paintCrownAndRibs(
      canvas,
      AzadiTowerFrame(
        palette: AzadiTowerPalette.connected,
        crownBrightness: cBright,
        crownOpacities: cOp,
        ribDrawProgress: ribDraw,
      ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SplashCrownAndRibsPainter oldDelegate) {
    if (oldDelegate.ms >= 1220.0 && ms >= 1220.0) return false;
    return oldDelegate.ms != ms;
  }
}

class _ArchWatermarkPainter extends CustomPainter {
  const _ArchWatermarkPainter({required this.strokeColor});

  final Color strokeColor;

  static final Path _outerArch = Path()
    ..moveTo(120, 400)
    ..cubicTo(175, 240, 235, 120, 300, 68)
    ..cubicTo(365, 120, 425, 240, 480, 400);

  static final Path _innerArch = Path()
    ..moveTo(180, 400)
    ..cubicTo(215, 285, 258, 205, 300, 175)
    ..cubicTo(342, 205, 385, 285, 420, 400);

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 600.0;
    final sy = size.height / 400.0;
    canvas.save();
    canvas.scale(sx, sy);

    canvas.drawPath(
      _outerArch,
      Paint()
        ..isAntiAlias = true
        ..filterQuality = FilterQuality.high
        ..color = strokeColor.withValues(alpha: 0.045)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke,
    );
    canvas.drawPath(
      _innerArch,
      Paint()
        ..isAntiAlias = true
        ..filterQuality = FilterQuality.high
        ..color = strokeColor.withValues(alpha: 0.035)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ArchWatermarkPainter oldDelegate) =>
      oldDelegate.strokeColor != strokeColor;
}

class _BootStatusRow extends StatelessWidget {
  const _BootStatusRow({
    required this.dotReady,
    required this.isLight,
    required this.text,
    required this.locale,
  });

  final bool dotReady;
  final bool isLight;
  final String text;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final dotColor = dotReady
        ? AzadiColors.statusConnected
        : (isLight ? AzadiColors.primary600 : AzadiColors.primary300);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: dotReady
                ? RadialGradient(
                    colors: [
                      AzadiColors.statusConnected,
                      AzadiColors.statusConnected.withValues(alpha: 0.45),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.65, 1.0],
                  )
                : null,
          ),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dotColor,
            ),
          ),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AzadiTypography.styleFor(
              locale,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color:
                  isLight ? AzadiColors.textDarkSub : AzadiColors.textLightSub,
            ),
          ),
        ),
      ],
    );
  }
}

class _ProgressTrack extends StatelessWidget {
  const _ProgressTrack({
    required this.progress,
    required this.isLight,
  });

  final double progress;
  final bool isLight;

  @override
  Widget build(BuildContext context) {
    final trackColor = isLight
        ? AzadiColors.marble300
        : AzadiColors.navy600.withValues(alpha: 0.55);

    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Container(
        width: double.infinity,
        height: 3,
        color: trackColor,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: progress.clamp(0.0, 1.0),
            child: Container(
              height: 3,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: LinearGradient(
                  begin: AlignmentDirectional.centerStart,
                  end: AlignmentDirectional.centerEnd,
                  stops: isLight
                      ? const [0.0, 0.50, 1.0]
                      : const [0.0, 0.45, 0.80, 1.0],
                  colors: isLight
                      ? const [
                          AzadiColors.primary700,
                          AzadiColors.primary600,
                          AzadiColors.primary500,
                        ]
                      : const [
                          AzadiColors.primary500,
                          AzadiColors.primary400,
                          AzadiColors.primary300,
                          AzadiColors.primary200,
                        ],
                ),
                // Soft shader-free highlight edge (avoids per-frame Gaussian blur).
                border: isLight
                    ? null
                    : Border.all(
                        color: AzadiColors.primary300.withValues(alpha: 0.25),
                        width: 0.5,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TrustFooterMeta extends StatelessWidget {
  const _TrustFooterMeta({this.isLight = false});

  final bool isLight;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        'v1.0.0 • NO-LOGS • ENCRYPTED',
        style: AzadiTypography.tabularMetricsStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
          color: isLight
              ? AzadiColors.textDarkSub.withValues(alpha: 0.80)
              : AzadiColors.textMuted,
        ),
      ),
    );
  }
}

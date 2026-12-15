import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/constants/brand_constants.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/remote_config/update_service.dart';
import '../../core/telemetry/live_traffic_monitor.dart';
import '../../core/vpn/stage1_relays.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_state.dart';
import '../../platform/android/android_vpn_engine_adapter.dart';
import '../../platform/window/window_bridge.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_dialogs.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_tower_painter.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/vpn_connect_action.dart';
import '../theme/azadi_colors.dart';
import '../theme/azadi_typography.dart';
import '../widgets/connect_button/azadi_connect_button.dart';
import '../widgets/remote/announcement_banner_card.dart';
import '../widgets/remote/update_gate_widgets.dart';

/// Mobile Home screen matching `assets/ui-layouts/android/*/azadi_vpn_home_mobile_*`:
/// sticky top bar (`Donate` + `Bell`), clean one-tap Squircle Connect stage,
/// live IP + Download/Upload telemetry card with mini curve, active Stage 1
/// relay selector, and `Smart Route` + OS `Always-on VPN & Kill Switch` pills.
class MobileHomeScreen extends ConsumerStatefulWidget {
  const MobileHomeScreen({
    super.key,
    required this.onOpenServers,
  });

  final VoidCallback onOpenServers;

  @override
  ConsumerState<MobileHomeScreen> createState() => _MobileHomeScreenState();
}

class _MobileHomeScreenState extends ConsumerState<MobileHomeScreen> {
  Timer? _tickTimer;
  int _elapsedSeconds = 0;
  bool _optionalUpdateDismissed = false;
  bool _ipCopied = false;

  @override
  void initState() {
    super.initState();
    _syncSessionClock(
      ref.read(vpnControllerProvider),
      isWindowVisible: ref.read(windowVisibilityProvider),
    );
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  void _syncSessionClock(
    VpnSessionState state, {
    required bool isWindowVisible,
  }) {
    _tickTimer?.cancel();
    _tickTimer = null;
    if (state.isConnected && state.connectedAt != null) {
      _elapsedSeconds = DateTime.now().difference(state.connectedAt!).inSeconds;
      if (!isWindowVisible) return;
      _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || state.connectedAt == null) return;
        setState(() {
          _elapsedSeconds =
              DateTime.now().difference(state.connectedAt!).inSeconds;
        });
      });
    } else {
      _elapsedSeconds = 0;
    }
  }

  @visibleForTesting
  bool get isSessionClockActiveForTesting =>
      _tickTimer != null && _tickTimer!.isActive;

  @override
  Widget build(BuildContext context) {
    ref.listen<VpnSessionState>(vpnControllerProvider, (_, next) {
      _syncSessionClock(
        next,
        isWindowVisible: ref.read(windowVisibilityProvider),
      );
    });
    ref.listen<bool>(windowVisibilityProvider, (_, visible) {
      _syncSessionClock(
        ref.read(vpnControllerProvider),
        isWindowVisible: visible,
      );
    });

    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final vpn = ref.watch(vpnControllerProvider);
    final telemetry = ref.watch(liveTrafficMonitorProvider);
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final relaysUi = ref.watch(stage1RelaysProvider);
    final relaysNotifier = ref.read(stage1RelaysProvider.notifier);
    final relayGroups = relaysNotifier.buildGroups(remoteConfig: remoteConfig);
    final homeRelay = resolveHomeRelayPresentation(
      preferredRelayId: settings.preferredRelayId,
      routeMode: settings.routeMode,
      groups: relayGroups,
      pingsMs: relaysUi.pingsMs,
      isFa: isFa,
      l10n: l10n,
      liveLatencyMs: vpn.latencyMs,
      vpnStatus: vpn.status,
      activeTransport: vpn.activeTransport,
    );
    final activeRelay = homeRelay;
    final homeRelayTitle = homeRelay.title;
    final isDefaultSmartSubtitle =
        settings.routeMode == AzadiRouteMode.smartConnect &&
            !settings.preferredRelayId.startsWith('emergency:') &&
            (vpn.activeTransport == null ||
                vpn.activeTransport!.trim().isEmpty);
    final homeRelaySubtitle = isDefaultSmartSubtitle
        ? (isFa ? 'خودکار: Turbo به Global' : 'Auto: Turbo → Global')
        : homeRelay.subtitle;

    final announcements = ref
        .watch(activeAnnouncementsProvider)
        .where((a) => a.displayMode == AnnouncementDisplayMode.banner)
        .toList(growable: false);
    final updateEval = ref.watch(appUpdateEvaluationProvider);
    const playCompileFlag = bool.fromEnvironment('IS_PLAY_FLAVOR');
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final hideDonateForPlay = isAndroid &&
        (playCompileFlag ||
            ref.watch(appBuildFlavorInfoProvider).maybeWhen(
                  data: (isPlay) => isPlay,
                  orElse: () => true,
                ));
    final hasNotifs = ref.watch(activeAnnouncementsProvider).isNotEmpty ||
        updateEval.level != UpdateGateLevel.upToDate;

    final statusAccent = AzadiFormatters.statusAccent(vpn.status, palette);
    final connectedEmphasisColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);
    final statusHeadline = switch (vpn.status) {
      VpnConnectionStatus.idle =>
        isFa ? 'برای اتصال، آزادی را لمس کنید' : 'Tap Azadi to Connect',
      VpnConnectionStatus.connecting =>
        isFa ? 'در حال امن‌سازی تونل...' : 'Securing Tunnel...',
      VpnConnectionStatus.connected =>
        isFa ? 'اتصال امن برقرار است' : 'Protected & Encrypted',
      VpnConnectionStatus.error =>
        isFa ? 'اتصال ناموفق بود' : 'Connection Failed',
    };

    final displayIp = !vpn.isConnected
        ? '--.--.--.--'
        : (telemetry.ipMasked
            ? '•••.•••.•••.•••'
            : (telemetry.exitIp ?? (isFa ? 'در حال دریافت...' : 'Resolving...')));

    final downloadToneColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF059669);
    final downloadIconColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);
    final uploadToneColor =
        palette.isDark ? AzadiColors.statusInfo : const Color(0xFF0284C7);
    final uploadIconColor =
        palette.isDark ? AzadiColors.statusInfo : const Color(0xFF0369A1);

    return Column(
      children: [
        // Sticky Mobile Header matching Stitch px-4 pt-3 pb-2 (borderless)
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          color: palette.canvas.withValues(alpha: 0.94),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Semantics(
                        label: BrandConstants.appName,
                        child: CustomPaint(
                          key: const Key('mobile_home_brand_wordmark'),
                          size: const Size(153, 24),
                          painter: AzadiWordmarkPainter(
                            isLight: !palette.isDark,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (!hideDonateForPlay) ...[
                const SizedBox(width: 12),
                AzadiDonatePillButton(
                  compact: true,
                  label: isFa ? 'حمایت' : 'Donate',
                  onTap: () => launchSafeExternalHttpsUrl(
                    remoteConfig.officialLinks.donate,
                  ),
                ),
                const SizedBox(width: 8),
              ] else
                const SizedBox(width: 12),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Semantics(
                    button: true,
                    label: isFa ? 'اعلان‌ها' : 'Notifications',
                    child: AzadiHoverRegion(
                      onTap: () => showAzadiNotificationsDialog(context),
                      borderRadius: BorderRadius.circular(10),
                      builder: (context, hovered) => AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: hovered
                              ? palette.cardSurfaceHover
                              : palette.cardSurface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: hovered
                                ? palette.accent.withValues(alpha: 0.50)
                                : palette.borderStrong,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: AzadiIcon(
                          AzadiIconId.bell,
                          size: 20,
                          state: hasNotifs
                              ? AzadiIconState.active
                              : AzadiIconState.inactive,
                        ),
                      ),
                    ),
                  ),
                  if (hasNotifs)
                    PositionedDirectional(
                      top: 8,
                      end: 8,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.accent,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),

        // Scrollable Body tailored cleanly to phones (360..430px)
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compactHero = constraints.maxHeight < 630;
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 24).clamp(0.0, 1400.0),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (!_optionalUpdateDismissed &&
                              updateEval.level == UpdateGateLevel.optional ||
                          announcements.isNotEmpty)
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_optionalUpdateDismissed &&
                                updateEval.level == UpdateGateLevel.optional)
                              OptionalUpdateBannerCard(
                                evaluation: updateEval,
                                onDismissed: () => setState(
                                  () => _optionalUpdateDismissed = true,
                                ),
                              ),
                            for (final ann in announcements)
                              AnnouncementBannerCard(announcement: ann),
                          ],
                        ),

                      // Hero Squircle Stage (Stitch 236px desktop/mobile proportion)
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: compactHero ? 4 : 8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AzadiConnectButton(
                              stageSize: compactHero ? 192 : 236,
                              status: vpn.status,
                              transitionSeq: vpn.transitionSeq,
                              semanticLabel: vpn.isConnected
                                  ? l10n.connectButtonDisconnectSemantic
                                  : (vpn.isConnecting
                                      ? l10n.connectButtonCancelSemantic
                                      : l10n.connectButtonConnectSemantic),
                              onPressed: () =>
                                  triggerAzadiPrimaryVpnAction(context, ref),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (vpn.isConnected) ...[
                                  AzadiIcon(
                                    AzadiIconId.shieldProtected,
                                    size: 20,
                                    color: connectedEmphasisColor,
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Flexible(
                                  child: Text(
                                    statusHeadline,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: compactHero ? 20 : 22,
                                      fontWeight: FontWeight.w800,
                                      color: (vpn.isIdle || vpn.isConnected)
                                          ? palette.textMain
                                          : statusAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 24),
                              child: Center(
                                child: vpn.isConnected
                                    ? FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Directionality(
                                              textDirection: TextDirection.ltr,
                                              child: Text(
                                                AzadiFormatters
                                                    .formatDurationHms(
                                                  _elapsedSeconds,
                                                  isFa: isFa,
                                                ),
                                                style: AzadiTypography
                                                    .sessionTimerStyle(
                                                  isFa: isFa,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: connectedEmphasisColor,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              '•',
                                              style: TextStyle(
                                                color: palette.textSub,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Directionality(
                                              textDirection: TextDirection.ltr,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: palette.activeTint,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: palette.activeBorder,
                                                  ),
                                                ),
                                                child: Text(
                                                  AzadiFormatters
                                                      .activeStage1TransportLabel(
                                                    vpn,
                                                    settings,
                                                    isFa: isFa,
                                                  ),
                                                  style: AzadiTypography
                                                      .tabularMetricsStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: palette.isDark
                                                        ? palette.accent
                                                        : AzadiColors.primary700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    : (vpn.isConnecting &&
                                            vpn.warpStage !=
                                                WarpConnectionStage.none &&
                                            vpn.warpStage !=
                                                WarpConnectionStage.connected)
                                        ? AzadiWarpStatusPill(
                                            warpStage: vpn.warpStage,
                                            isFa: isFa,
                                            compact: true,
                                          )
                                        : (vpn.isConnecting || vpn.isError)
                                            ? Text(
                                                vpn.isConnecting
                                                    ? (vpn.connectingStage ??
                                                        l10n.vpnConnectingSub)
                                                    : (vpn.errorCode ==
                                                            VpnErrorCode
                                                                .globalNodeUnavailable
                                                        ? l10n
                                                            .vpnErrorGlobalNodeUnavailable
                                                        : l10n
                                                            .vpnErrorHandshakeTimeout),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: statusAccent,
                                                ),
                                              )
                                            : Text(
                                            l10n.vpnIdleSub,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: palette.textSub,
                                            ),
                                          ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Telemetry + Relay Selector + Quick Action Toggles Stack
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Telemetry Card
                          AzadiSurfaceCard(
                            padding: EdgeInsets.zero,
                            borderColor: palette.borderStrong,
                            child: Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        color: palette.isDark
                                            ? palette.borderStrong
                                                .withValues(alpha: 0.60)
                                            : palette.borderStrong,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      AzadiIcon(
                                        AzadiIconId.ipLocation,
                                        size: 16,
                                        color: vpn.isConnected
                                            ? palette.accent
                                            : palette.textSub,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        isFa ? 'آدرس IP' : 'IP Address',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: palette.textSub,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.centerStart,
                                          child: Directionality(
                                            textDirection: (vpn.isConnected &&
                                                    telemetry.exitIp == null &&
                                                    !telemetry.ipMasked)
                                                ? (isFa
                                                    ? TextDirection.rtl
                                                    : TextDirection.ltr)
                                                : TextDirection.ltr,
                                            child: Text(
                                              AzadiFormatters.localizeDigits(
                                                displayIp,
                                                isFa: isFa && vpn.isConnected,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: (vpn.isConnected &&
                                                      telemetry.exitIp == null &&
                                                      !telemetry.ipMasked)
                                                  ? TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: palette.textSub,
                                                    )
                                                  : AzadiTypography
                                                      .tabularMetricsStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: palette.textMain,
                                                    ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _MobileMiniIconBtn(
                                        tooltip: telemetry.ipMasked
                                            ? (isFa ? 'نمایش IP' : 'Show IP')
                                            : (isFa ? 'مخفی کردن' : 'Hide IP'),
                                        icon: telemetry.ipMasked
                                            ? AzadiIconId.eyeOff
                                            : AzadiIconId.eye,
                                        onTap: () => ref
                                            .read(liveTrafficMonitorProvider
                                                .notifier)
                                            .toggleIpMask(),
                                      ),
                                      const SizedBox(width: 6),
                                      _MobileMiniIconBtn(
                                        tooltip: isFa ? 'کپی' : 'Copy',
                                        icon: _ipCopied
                                            ? AzadiIconId.check
                                            : AzadiIconId.copy,
                                        iconColor: _ipCopied
                                            ? connectedEmphasisColor
                                            : null,
                                        onTap: () async {
                                          await Clipboard.setData(
                                            ClipboardData(text: displayIp),
                                          );
                                          if (!mounted) return;
                                          setState(() => _ipCopied = true);
                                          Future<void>.delayed(
                                            const Duration(seconds: 2),
                                            () {
                                              if (mounted) {
                                                setState(
                                                  () => _ipCopied = false,
                                                );
                                              }
                                            },
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    10,
                                    14,
                                    4,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _MobileSpeedMetric(
                                          icon: AzadiIconId.download,
                                          dotColor: downloadToneColor,
                                          iconColor: downloadIconColor,
                                          label: isFa ? 'دانلود' : 'Download',
                                          speed: AzadiFormatters
                                              .formatSpeedBytesPerSec(
                                            telemetry.downBytesPerSec,
                                            isFa: isFa,
                                            connected: vpn.isConnected,
                                          ),
                                          total:
                                              AzadiFormatters.formatTotalBytes(
                                            telemetry.totalDownBytes,
                                            isFa: isFa,
                                            connected: vpn.isConnected,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Container(
                                        width: 1,
                                        height: 40,
                                        color: palette.isDark
                                            ? palette.borderStrong
                                                .withValues(alpha: 0.60)
                                            : palette.borderStrong,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: _MobileSpeedMetric(
                                          icon: AzadiIconId.upload,
                                          dotColor: uploadToneColor,
                                          iconColor: uploadIconColor,
                                          label: isFa ? 'آپلود' : 'Upload',
                                          speed: AzadiFormatters
                                              .formatSpeedBytesPerSec(
                                            telemetry.upBytesPerSec,
                                            isFa: isFa,
                                            connected: vpn.isConnected,
                                          ),
                                          total:
                                              AzadiFormatters.formatTotalBytes(
                                            telemetry.totalUpBytes,
                                            isFa: isFa,
                                            connected: vpn.isConnected,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ClipRRect(
                                  borderRadius: const BorderRadius.vertical(
                                    bottom: Radius.circular(15),
                                  ),
                                  child: AzadiBandwidthChart(
                                    samples: telemetry.history,
                                    connected: vpn.isConnected,
                                    height: compactHero ? 32 : 38,
                                    showUpload: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),

                          // Active Relay Selector
                          AzadiRelaySelectorCard(
                            title: homeRelayTitle,
                            subtitle: homeRelaySubtitle,
                            countryCode: resolveHomeCardEmblemCode(
                              preferredRelayId: settings.preferredRelayId,
                              routeMode: settings.routeMode,
                              vpnStatus: vpn.status,
                              defaultEmblemCode: activeRelay.countryCode,
                              activeTransport: vpn.activeTransport,
                              exitCountryCode: telemetry.exitCountryCode,
                            ),
                            pingMs: activeRelay.pingMs,
                            isFa: isFa,
                            borderColor: palette.borderStrong,
                            onTap: widget.onOpenServers,
                            onPingTap: vpn.isConnected
                                ? () => unawaited(
                                      ref
                                          .read(vpnControllerProvider.notifier)
                                          .refreshLiveLatencyNow(
                                            minInterval: const Duration(
                                              milliseconds: 1500,
                                            ),
                                          ),
                                    )
                                : null,
                            isRefreshingPing:
                                vpn.isConnected && vpn.isRefreshingLatency,
                          ),
                          const SizedBox(height: 10),

                          // Quick Action Toggles: Smart Route + Android Kill Switch
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: AzadiSurfaceCard(
                                    borderColor: palette.borderStrong,
                                    onTap: () {
                                      settingsNotifier.setSmartRouteEnabled(
                                        !settings.smartRouteEnabled,
                                      );
                                      ref
                                          .read(audioServiceProvider)
                                          .playFireAndForget(
                                            AzadiSoundEffect.tap,
                                            settings: settings,
                                          );
                                    },
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        AzadiIcon(
                                          AzadiIconId.smartRoute,
                                          size: 16,
                                          state: settings.smartRouteEnabled
                                              ? AzadiIconState.active
                                              : AzadiIconState.inactive,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Align(
                                            alignment:
                                                AlignmentDirectional.centerStart,
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: AlignmentDirectional
                                                  .centerStart,
                                              child: Text(
                                                l10n.smartRouteTitle,
                                                maxLines: 1,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: palette.textMain,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        AzadiSwitchPill(
                                          compact: true,
                                          value: settings.smartRouteEnabled,
                                          semanticLabel: l10n.smartRouteTitle,
                                          onChanged: (v) {
                                            settingsNotifier
                                                .setSmartRouteEnabled(v);
                                            ref
                                                .read(audioServiceProvider)
                                                .playFireAndForget(
                                                  AzadiSoundEffect.tap,
                                                  settings: settings,
                                                );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: AzadiSurfaceCard(
                                    borderColor: palette.borderStrong,
                                    onTap: () {
                                      ref
                                          .read(audioServiceProvider)
                                          .playFireAndForget(
                                            AzadiSoundEffect.tap,
                                            settings: settings,
                                          );
                                      ref
                                          .read(androidVpnBridgeProvider)
                                          .openAndroidVpnSettings();
                                    },
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        const AzadiIcon(
                                          AzadiIconId.killSwitch,
                                          size: 16,
                                          state: AzadiIconState.active,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Align(
                                            alignment:
                                                AlignmentDirectional.centerStart,
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: AlignmentDirectional
                                                  .centerStart,
                                              child: Text(
                                                l10n.killSwitchTitle,
                                                maxLines: 1,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: palette.textMain,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        const AzadiIcon(
                                          AzadiIconId.externalLink,
                                          size: 14,
                                          state: AzadiIconState.inactive,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MobileMiniIconBtn extends StatelessWidget {
  const _MobileMiniIconBtn({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.iconColor,
  });

  final String tooltip;
  final AzadiIconId icon;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Tooltip(
      message: tooltip,
      child: AzadiHoverRegion(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: hovered ? palette.canvasHover : palette.canvas,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: hovered
                  ? palette.accent.withValues(alpha: 0.50)
                  : palette.borderStrong,
            ),
          ),
          alignment: Alignment.center,
          child: AzadiIcon(
            icon,
            size: 14,
            color: iconColor ??
                (hovered ? palette.textMain : palette.iconDefault),
          ),
        ),
      ),
    );
  }
}

class _MobileSpeedMetric extends StatelessWidget {
  const _MobileSpeedMetric({
    required this.icon,
    required this.dotColor,
    required this.iconColor,
    required this.label,
    required this.speed,
    required this.total,
  });

  final AzadiIconId icon;
  final Color dotColor;
  final Color iconColor;
  final String label;
  final String speed;
  final String total;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: palette.textSub,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      speed,
                      maxLines: 1,
                      style: AzadiTypography.tabularMetricsStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: palette.textMain,
                      ),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    total,
                    maxLines: 1,
                    style: AzadiTypography.tabularMetricsStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: palette.textSub,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: dotColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: AzadiIcon(icon, size: 16, color: iconColor),
        ),
      ],
    );
  }
}

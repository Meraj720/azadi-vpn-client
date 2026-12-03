import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/constants/asset_paths.dart';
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
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_dialogs.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/country_flag_icon.dart';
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
    _syncSessionClock(ref.read(vpnControllerProvider));
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  void _syncSessionClock(VpnSessionState state) {
    _tickTimer?.cancel();
    if (state.isConnected && state.connectedAt != null) {
      _elapsedSeconds = DateTime.now().difference(state.connectedAt!).inSeconds;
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

  @override
  Widget build(BuildContext context) {
    ref.listen<VpnSessionState>(vpnControllerProvider, (_, next) {
      _syncSessionClock(next);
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
    final activeRelay = resolveActiveRelayDisplay(
      preferredRelayId: settings.preferredRelayId,
      groups: relayGroups,
      pingsMs: relaysUi.pingsMs,
      isFa: isFa,
      liveLatencyMs: vpn.latencyMs,
      vpnStatus: vpn.status,
      activeTransport: vpn.activeTransport,
    );

    final isEmergency = settings.preferredRelayId.startsWith('emergency:');
    final isGlobal = !isEmergency && settings.isGlobalAntiSanction;
    final homeRelayTitle = isEmergency
        ? activeRelay.title
        : (isGlobal ? l10n.homePlanGlobalTitle : l10n.homePlanTurboTitle);
    final homeRelaySubtitle = (vpn.isConnected || vpn.isConnecting)
        ? activeRelay.subtitle
        : (isGlobal
            ? (isFa
                ? 'sing-box • VLESS + XTLS-Vision + Reality'
                : 'sing-box • VLESS + XTLS-Vision + Reality')
            : (isFa
                ? 'Aether MASQUE • نهایت سرعت مستقیم'
                : 'Aether MASQUE (Direct) • Max Speed'));

    final announcements = ref
        .watch(activeAnnouncementsProvider)
        .where((a) => a.displayMode == AnnouncementDisplayMode.banner)
        .toList(growable: false);
    final updateEval = ref.watch(appUpdateEvaluationProvider);
    final hasNotifs = ref.watch(activeAnnouncementsProvider).isNotEmpty ||
        updateEval.level != UpdateGateLevel.upToDate;

    final statusAccent = AzadiFormatters.statusAccent(vpn.status, palette);
    final statusHeadline = switch (vpn.status) {
      VpnConnectionStatus.idle =>
        isFa ? 'برای اتصال ضربه بزنید' : 'Tap to Connect',
      VpnConnectionStatus.connecting =>
        isFa ? 'در حال برقراری تونل امن...' : 'Connecting...',
      VpnConnectionStatus.connected =>
        isFa ? 'اتصال امن برقرار است' : 'Protected',
      VpnConnectionStatus.error =>
        isFa ? 'اتصال برقرار نشد' : 'Connection Failed',
    };

    final displayIp = !vpn.isConnected
        ? '--.--.--.--'
        : (telemetry.ipMasked
            ? '•••.•••.•••.•••'
            : (telemetry.exitIp ?? (isFa ? 'در حال دریافت...' : 'Resolving...')));

    return Column(
      children: [
        // Sticky Mobile Header (60px)
        Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: palette.canvasDeep.withValues(alpha: 0.92),
            border: Border(
              bottom: BorderSide(
                color: palette.borderSubtle.withValues(alpha: 0.7),
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgPicture.asset(
                        AssetPaths.iconConnected,
                        width: 30,
                        height: 30,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: SvgPicture.asset(
                          palette.isDark
                              ? AssetPaths.wordmarkDark
                              : AssetPaths.wordmarkLight,
                          height: 18,
                          semanticsLabel: BrandConstants.appName,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AzadiDonatePillButton(
                label: isFa ? 'حمایت' : 'Donate',
                onTap: () => launchSafeExternalHttpsUrl(
                  remoteConfig.officialLinks.donate,
                ),
              ),
              const SizedBox(width: 8),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  InkWell(
                    onTap: () => showAzadiNotificationsDialog(context),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: palette.cardSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: palette.borderSubtle),
                      ),
                      alignment: Alignment.center,
                      child: AzadiIcon(
                        AzadiIconId.bell,
                        size: 18,
                        state: hasNotifs
                            ? AzadiIconState.active
                            : AzadiIconState.inactive,
                      ),
                    ),
                  ),
                  if (hasNotifs)
                    PositionedDirectional(
                      top: 6,
                      end: 6,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AzadiColors.statusError,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),

        // Scrollable Body tailored cleanly to phones
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compactHero = constraints.maxHeight < 620;
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 32).clamp(0.0, 1400.0),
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

                      // Hero Squircle Stage
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: compactHero ? 4 : 10,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AzadiConnectButton(
                              stageSize: compactHero ? 196 : 228,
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
                                    color: statusAccent,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    statusHeadline,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: vpn.isIdle
                                          ? palette.textMain
                                          : statusAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            if (vpn.isConnected)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Text(
                                      AzadiFormatters.formatDurationHms(
                                        _elapsedSeconds,
                                        isFa: isFa,
                                      ),
                                      style: AzadiTypography
                                          .tabularMetricsStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: statusAccent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '•',
                                    style: TextStyle(color: palette.textSub),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.activeTint,
                                      borderRadius: BorderRadius.circular(6),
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
                                        fontSize: 11,
                                        color: palette.accent,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else if (vpn.isConnecting || vpn.isError)
                              Text(
                                vpn.isConnecting
                                    ? (vpn.connectingStage ??
                                        l10n.vpnConnectingSub)
                                    : (vpn.errorCode ==
                                            VpnErrorCode.globalNodeUnavailable
                                        ? l10n.vpnErrorGlobalNodeUnavailable
                                        : l10n.vpnErrorHandshakeTimeout),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: statusAccent,
                                ),
                              )
                            else
                              Text(
                                l10n.vpnIdleSub,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: palette.textSub,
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
                            child: Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        color: palette.borderSubtle
                                            .withValues(alpha: 0.65),
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      AzadiIcon(
                                        AzadiIconId.ipLocation,
                                        size: 17,
                                        color: vpn.isConnected
                                            ? palette.accent
                                            : palette.textMuted,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isFa ? 'آدرس IP' : 'IP Address',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: palette.textSub,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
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
                                                    fontWeight: FontWeight.w600,
                                                    color: palette.textSub,
                                                  )
                                                : AzadiTypography
                                                    .tabularMetricsStyle(
                                                    fontSize: 13,
                                                    color: palette.textMain,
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
                                      const SizedBox(width: 4),
                                      _MobileMiniIconBtn(
                                        tooltip: isFa ? 'کپی' : 'Copy',
                                        icon: _ipCopied
                                            ? AzadiIconId.check
                                            : AzadiIconId.copy,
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
                                    6,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _MobileSpeedMetric(
                                          icon: AzadiIconId.download,
                                          iconColor: palette.accent,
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
                                      Container(
                                        width: 1,
                                        height: 36,
                                        color: palette.borderSubtle,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: _MobileSpeedMetric(
                                          icon: AzadiIconId.upload,
                                          iconColor: AzadiColors.statusInfo,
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
                                    height: 28,
                                    showUpload: false,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),

                          // Active Relay Selector + Rescan Gateway
                          Row(
                            children: [
                              Expanded(
                                child: AzadiRelaySelectorCard(
                                  title: homeRelayTitle,
                                  subtitle: homeRelaySubtitle,
                                  countryCode: (vpn.isConnected &&
                                          telemetry.exitCountryCode != null &&
                                          CountryFlagIcon.isSupportedCountry(
                                            telemetry.exitCountryCode!,
                                          ))
                                      ? telemetry.exitCountryCode!
                                      : (isGlobal ? 'auto' : activeRelay.countryCode),
                                  pingMs: activeRelay.pingMs,
                                  isFa: isFa,
                                  onTap: widget.onOpenServers,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Tooltip(
                                message: l10n.rescanGatewayTooltip,
                                child: AzadiSurfaceCard(
                                  onTap: vpn.isConnected
                                      ? () => ref
                                          .read(vpnControllerProvider.notifier)
                                          .rescanGateway()
                                      : null,
                                  padding: const EdgeInsets.all(14),
                                  child: AzadiIcon(
                                    AzadiIconId.refreshPing,
                                    size: 18,
                                    state: vpn.isConnected
                                        ? AzadiIconState.active
                                        : AzadiIconState.inactive,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Quick Action Toggles: Smart Route + Android Kill Switch
                          Row(
                            children: [
                              Expanded(
                                child: AzadiSurfaceCard(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      AzadiIcon(
                                        AzadiIconId.smartRoute,
                                        size: 18,
                                        state: settings.smartRouteEnabled
                                            ? AzadiIconState.active
                                            : AzadiIconState.inactive,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          isFa ? 'مسیر هوشمند' : 'Smart Route',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: palette.textMain,
                                          ),
                                        ),
                                      ),
                                      AzadiSwitchPill(
                                        value: settings.smartRouteEnabled,
                                        semanticLabel: l10n.smartRouteTitle,
                                        onChanged: (v) {
                                          settingsNotifier.setSmartRouteEnabled(
                                            v,
                                          );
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
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    children: [
                                      const AzadiIcon(
                                        AzadiIconId.shieldProtected,
                                        size: 18,
                                        state: AzadiIconState.active,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          isFa
                                              ? 'کلید قطع اضطراری'
                                              : 'Always-on VPN',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: palette.textMain,
                                          ),
                                        ),
                                      ),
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
  });

  final String tooltip;
  final AzadiIconId icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: palette.canvas,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.borderSubtle),
          ),
          alignment: Alignment.center,
          child: AzadiIcon(icon, size: 14, state: AzadiIconState.inactive),
        ),
      ),
    );
  }
}

class _MobileSpeedMetric extends StatelessWidget {
  const _MobileSpeedMetric({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.speed,
    required this.total,
  });

  final AzadiIconId icon;
  final Color iconColor;
  final String label;
  final String speed;
  final String total;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AzadiIcon(icon, size: 13, color: iconColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: palette.textSub,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            speed,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AzadiTypography.tabularMetricsStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: palette.textMain,
            ),
          ),
        ),
        Text(
          total,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AzadiTypography.tabularMetricsStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            color: palette.textSub,
          ),
        ),
      ],
    );
  }
}

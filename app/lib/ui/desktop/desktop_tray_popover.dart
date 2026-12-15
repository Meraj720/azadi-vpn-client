import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/constants/asset_paths.dart';
import '../../core/constants/brand_constants.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/telemetry/live_traffic_monitor.dart';
import '../../core/vpn/stage1_relays.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_state.dart';
import '../../platform/window/window_bridge.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_tower_painter.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/vpn_connect_action.dart';
import '../theme/azadi_colors.dart';
import '../theme/azadi_typography.dart';
import '../widgets/connect_button/azadi_connect_button.dart';

/// Compact 372x480 Windows 11 System Tray Popover matching
/// `assets/ui-layouts/windows/*/azadi_vpn_system_tray_popover_*`
/// with miniature live Squircle button, exit IP, speed strip, Stage 1 drawer,
/// Local Proxy / System Proxy / TUN switcher, Smart Route, Kill Switch,
/// and red Quit footer action.
class DesktopTrayPopoverWindow extends ConsumerStatefulWidget {
  const DesktopTrayPopoverWindow({
    super.key,
    required this.onOpenSettingsInMainWindow,
    required this.onQuitRequested,
  });

  final VoidCallback onOpenSettingsInMainWindow;
  final Future<void> Function() onQuitRequested;

  @override
  ConsumerState<DesktopTrayPopoverWindow> createState() =>
      _DesktopTrayPopoverWindowState();
}

class _DesktopTrayPopoverWindowState
    extends ConsumerState<DesktopTrayPopoverWindow> {
  Timer? _clockTimer;
  Timer? _ipCopyTimer;
  int _elapsedSeconds = 0;
  bool _drawerExpanded = false;
  bool _ipCopied = false;

  @override
  void initState() {
    super.initState();
    _syncClock(
      ref.read(vpnControllerProvider),
      isWindowVisible: ref.read(windowVisibilityProvider),
    );
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ipCopyTimer?.cancel();
    super.dispose();
  }

  void _syncClock(
    VpnSessionState vpn, {
    required bool isWindowVisible,
  }) {
    _clockTimer?.cancel();
    _clockTimer = null;
    if (vpn.isConnected && vpn.connectedAt != null) {
      _elapsedSeconds = DateTime.now().difference(vpn.connectedAt!).inSeconds;
      if (!isWindowVisible) return;
      _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || vpn.connectedAt == null) return;
        setState(() {
          _elapsedSeconds =
              DateTime.now().difference(vpn.connectedAt!).inSeconds;
        });
      });
    } else {
      _elapsedSeconds = 0;
    }
  }

  Future<void> _copyExitIp(String? exitIp, bool connected) async {
    if (!connected || exitIp == null) return;
    await Clipboard.setData(ClipboardData(text: exitIp));
    if (!mounted) return;
    _ipCopyTimer?.cancel();
    setState(() => _ipCopied = true);
    _ipCopyTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() => _ipCopied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<VpnSessionState>(vpnControllerProvider, (_, next) {
      _syncClock(
        next,
        isWindowVisible: ref.read(windowVisibilityProvider),
      );
    });
    ref.listen<bool>(windowVisibilityProvider, (_, visible) {
      _syncClock(
        ref.read(vpnControllerProvider),
        isWindowVisible: visible,
      );
    });

    final palette = context.azadiColors;
    final l10n = AppLocalizations.of(context);
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final vpn = ref.watch(vpnControllerProvider);
    final telemetry = ref.watch(liveTrafficMonitorProvider);
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final relaysUi = ref.watch(stage1RelaysProvider);
    final relaysNotifier = ref.read(stage1RelaysProvider.notifier);
    final groups = relaysNotifier.buildGroups(remoteConfig: remoteConfig);
    final activeRelay = resolveHomeRelayPresentation(
      preferredRelayId: settings.preferredRelayId,
      routeMode: settings.routeMode,
      groups: groups,
      pingsMs: relaysUi.pingsMs,
      isFa: isFa,
      l10n: l10n,
      liveLatencyMs: vpn.latencyMs,
      vpnStatus: vpn.status,
      activeTransport: vpn.activeTransport,
    );

    final isDefaultSmartSubtitle =
        settings.routeMode == AzadiRouteMode.smartConnect &&
            !settings.preferredRelayId.startsWith('emergency:') &&
            (vpn.activeTransport == null ||
                vpn.activeTransport!.trim().isEmpty);
    final relaySubtitle = isDefaultSmartSubtitle
        ? (isFa ? 'خودکار: Turbo به Global' : 'Auto: Turbo → Global')
        : activeRelay.subtitle;

    final displayCountryCode = resolveHomeCardEmblemCode(
      preferredRelayId: settings.preferredRelayId,
      routeMode: settings.routeMode,
      vpnStatus: vpn.status,
      defaultEmblemCode: activeRelay.countryCode,
      activeTransport: vpn.activeTransport,
      exitCountryCode: telemetry.exitCountryCode,
      suppressAllCountryFlagsForWarp: false,
    );

    final statusAccent = AzadiFormatters.statusAccent(vpn.status, palette);
    final statusTitle = switch (vpn.status) {
      VpnConnectionStatus.connected => isFa ? 'متصل و امن' : 'Protected',
      VpnConnectionStatus.connecting =>
        isFa ? 'در حال اتصال...' : 'Connecting...',
      VpnConnectionStatus.error => isFa ? 'خطای اتصال' : 'Error',
      VpnConnectionStatus.idle => isFa ? 'آماده اتصال' : 'Disconnected',
    };

    final displayIp = !vpn.isConnected
        ? '--.--.--.--'
        : (telemetry.exitIp ?? (isFa ? 'در حال دریافت...' : 'Resolving...'));

    final emergencyRelays = groups
        .where((g) => g.category == Stage1RelayCategory.emergency)
        .expand((g) => g.relays)
        .take(3)
        .toList(growable: false);

    final downAccent = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);
    final upAccent =
        palette.isDark ? AzadiColors.statusInfo : const Color(0xFF0369A1);

    const outerBorderRadius = BorderRadius.all(Radius.circular(15.5));

    return Scaffold(
      backgroundColor: palette.canvas,
      body: ClipRRect(
        borderRadius: outerBorderRadius,
        child: Container(
          key: const Key('tray_popover_shell'),
          color: palette.canvas,
          foregroundDecoration: BoxDecoration(
            borderRadius: outerBorderRadius,
            border: Border.all(
              color: palette.borderStrong,
              width: 1.5,
              strokeAlign: BorderSide.strokeAlignInside,
            ),
          ),
          child: Column(
          children: [
            // Compact Top Bar (48px)
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: palette.canvasDeep,
                border: Border(
                  bottom: BorderSide(
                    color: palette.borderStrong.withValues(alpha: 0.60),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SvgPicture.asset(
                              AssetPaths.iconConnected,
                              key: const Key('tray_popover_brand_logo'),
                              width: 26,
                              height: 26,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Semantics(
                                  label: BrandConstants.appName,
                                  child: CustomPaint(
                                    key: const Key(
                                      'tray_popover_brand_wordmark',
                                    ),
                                    size: const Size(114.75, 18),
                                    painter: AzadiWordmarkPainter(
                                      isLight: !palette.isDark,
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
                  const SizedBox(width: 8),
                  _TrayHeaderIconBtn(
                    tooltip: l10n.navSettings,
                    icon: AzadiIconId.settings,
                    onTap: () {
                      widget.onOpenSettingsInMainWindow();
                      ref.read(windowBridgeProvider).showWindow();
                    },
                  ),
                  const SizedBox(width: 6),
                  _TrayHeaderIconBtn(
                    tooltip:
                        isFa ? 'باز کردن پنجره کامل' : 'Open Full Window',
                    icon: AzadiIconId.externalLink,
                    onTap: () => ref.read(windowBridgeProvider).showWindow(),
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Hero Row (Miniature Squircle Connect + Status + IP)
                    AzadiSurfaceCard(
                      padding: const EdgeInsets.all(12),
                      borderColor: palette.borderStrong,
                      child: Row(
                        children: [
                          AzadiConnectButton(
                            stageSize: 94,
                            status: vpn.status,
                            transitionSeq: vpn.transitionSeq,
                            semanticLabel: l10n.connectButtonConnectSemantic,
                            onPressed: () =>
                                triggerAzadiPrimaryVpnAction(context, ref),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (vpn.isConnected) ...[
                                      AzadiIcon(
                                        AzadiIconId.shieldProtected,
                                        size: 18,
                                        color: statusAccent,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Expanded(
                                      child: Text(
                                        statusTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w800,
                                          color: (vpn.isIdle || vpn.isConnected)
                                              ? palette.textMain
                                              : statusAccent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Directionality(
                                  textDirection: TextDirection.ltr,
                                  child: Row(
                                    mainAxisAlignment: isFa
                                        ? MainAxisAlignment.end
                                        : MainAxisAlignment.start,
                                    children: [
                                      Text(
                                        AzadiFormatters.formatDurationHms(
                                          _elapsedSeconds,
                                          isFa: isFa,
                                        ),
                                        style: AzadiTypography
                                            .sessionTimerStyle(
                                          isFa: isFa,
                                          fontSize: 12.5,
                                          color: statusAccent,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: palette.activeTint,
                                            borderRadius:
                                                BorderRadius.circular(5),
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
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AzadiTypography
                                                .tabularMetricsStyle(
                                              fontSize: 10.5,
                                              color: palette.isDark
                                                  ? palette.accent
                                                  : const Color(0xFF134E4A),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.only(top: 6),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      top: BorderSide(
                                        color: palette.borderStrong
                                            .withValues(alpha: 0.50),
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        isFa ? 'آی‌پی' : 'IP',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: palette.textSub,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Align(
                                          alignment: isFa
                                              ? Alignment.centerRight
                                              : Alignment.centerLeft,
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: isFa
                                                ? Alignment.centerRight
                                                : Alignment.centerLeft,
                                            child: Directionality(
                                              textDirection: (vpn.isConnected &&
                                                      telemetry.exitIp == null)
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
                                                softWrap: false,
                                                style: (vpn.isConnected &&
                                                        telemetry.exitIp ==
                                                            null)
                                                    ? TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: palette.textSub,
                                                      )
                                                    : AzadiTypography
                                                        .tabularMetricsStyle(
                                                        fontSize: 12,
                                                        color: palette.textMain,
                                                      ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _TrayCopyIpButton(
                                        copied: _ipCopied,
                                        tooltip:
                                            isFa ? 'کپی آی‌پی' : 'Copy IP',
                                        connectedColor: downAccent,
                                        onTap: () => _copyExitIp(
                                          telemetry.exitIp,
                                          vpn.isConnected,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Live Speed Strip
                    AzadiSurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      borderColor: palette.borderStrong,
                      child: Row(
                        children: [
                          Expanded(
                            child: _TraySpeedCell(
                              label: isFa ? 'دانلود' : 'Download',
                              speed: AzadiFormatters.formatSpeedBytesPerSec(
                                telemetry.downBytesPerSec,
                                isFa: isFa,
                                connected: vpn.isConnected,
                              ),
                              color: downAccent,
                              icon: AzadiIconId.download,
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 28,
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            color: palette.borderStrong.withValues(
                              alpha: palette.isDark ? 0.70 : 0.80,
                            ),
                          ),
                          Expanded(
                            child: _TraySpeedCell(
                              label: isFa ? 'آپلود' : 'Upload',
                              speed: AzadiFormatters.formatSpeedBytesPerSec(
                                telemetry.upBytesPerSec,
                                isFa: isFa,
                                connected: vpn.isConnected,
                              ),
                              color: upAccent,
                              icon: AzadiIconId.upload,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Active Relay + Inline Quick Drawer
                    AzadiRelaySelectorCard(
                      compact: true,
                      expandedArrow: _drawerExpanded,
                      borderColor: palette.borderStrong,
                      title: activeRelay.title,
                      subtitle: relaySubtitle,
                      countryCode: displayCountryCode,
                      pingMs: activeRelay.pingMs,
                      isFa: isFa,
                      onTap: () =>
                          setState(() => _drawerExpanded = !_drawerExpanded),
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
                    if (_drawerExpanded) ...[
                      const SizedBox(height: 6),
                      AzadiSurfaceCard(
                        padding: const EdgeInsets.all(6),
                        borderColor: palette.borderStrong,
                        child: Column(
                          children: [
                            _TrayQuickRelayOption(
                              title: l10n.freePlanSmartTitle,
                              selected: settings.isSmartConnect,
                              pingMs: (vpn.isConnected &&
                                      settings.isSmartConnect)
                                  ? (vpn.latencyMs ??
                                      bestSmartConnectPingMs(relaysUi.pingsMs))
                                  : bestSmartConnectPingMs(relaysUi.pingsMs),
                              isFa: isFa,
                              onTap: () {
                                unawaited(
                                  ref
                                      .read(vpnControllerProvider.notifier)
                                      .switchFreeRouteMode(
                                        AzadiRouteMode.smartConnect,
                                      ),
                                );
                                setState(() => _drawerExpanded = false);
                              },
                            ),
                            _TrayQuickRelayOption(
                              title: l10n.freePlanTurboTitle,
                              selected: settings.isTurboMode,
                              pingMs: (vpn.isConnected && settings.isTurboMode)
                                  ? (vpn.latencyMs ??
                                      relaysUi.pingsMs['aether_masque'] ??
                                      relaysUi.pingsMs['aether_wg'])
                                  : (relaysUi.pingsMs['aether_masque'] ??
                                      relaysUi.pingsMs['aether_wg']),
                              isFa: isFa,
                              onTap: () {
                                unawaited(
                                  ref
                                      .read(vpnControllerProvider.notifier)
                                      .switchFreeRouteMode(
                                        AzadiRouteMode.autoDirect,
                                      ),
                                );
                                setState(() => _drawerExpanded = false);
                              },
                            ),
                            _TrayQuickRelayOption(
                              title: l10n.freePlanGlobalTitle,
                              selected: settings.isGlobalAntiSanction,
                              pingMs: (vpn.isConnected &&
                                      settings.isGlobalAntiSanction)
                                  ? (vpn.latencyMs ??
                                      relaysUi.pingsMs['global_reality'])
                                  : relaysUi.pingsMs['global_reality'],
                              isFa: isFa,
                              onTap: () {
                                unawaited(
                                  ref
                                      .read(vpnControllerProvider.notifier)
                                      .switchFreeRouteMode(
                                        AzadiRouteMode.globalReality,
                                      ),
                                );
                                setState(() => _drawerExpanded = false);
                              },
                            ),
                            for (final r in emergencyRelays)
                              _TrayQuickRelayOption(
                                title: isFa ? r.titleFa : r.titleEn,
                                selected: settings.preferredRelayId == r.id,
                                pingMs: (vpn.isConnected &&
                                        settings.preferredRelayId == r.id)
                                    ? (vpn.latencyMs ?? relaysUi.pingsMs[r.id])
                                    : relaysUi.pingsMs[r.id],
                                isFa: isFa,
                                onTap: () {
                                  settingsNotifier.setPreferredRelayId(r.id);
                                  setState(() => _drawerExpanded = false);
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Mode Switcher (44px, matching Smart Route & Kill Switch cards below)
                    AzadiSegmentedControl<WindowsConnectionMode>(
                      key: const Key('tray_popover_mode_bar'),
                      height: 44,
                      expanded: true,
                      filledActive: false,
                      selectedValue: settings.windowsConnectionMode,
                      onSelected: (m) => ref
                          .read(vpnControllerProvider.notifier)
                          .switchWindowsConnectionMode(m),
                      options: [
                        (
                          value: WindowsConnectionMode.localProxy,
                          label: isFa ? 'پروکسی محلی' : 'Local Proxy',
                        ),
                        (
                          value: WindowsConnectionMode.systemProxy,
                          label: isFa ? 'پروکسی سیستم' : 'System Proxy',
                        ),
                        (
                          value: WindowsConnectionMode.tun,
                          label: isFa ? 'TUN' : 'TUN',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // 2 Compact Quick Toggles: Smart Route & Kill Switch
                    Row(
                      children: [
                        Expanded(
                          child: _TrayCompactSwitch(
                            icon: AzadiIconId.smartRoute,
                            label: isFa ? 'مسیریابی هوشمند' : 'Smart Route',
                            value: settings.smartRouteEnabled,
                            onChanged: settingsNotifier.setSmartRouteEnabled,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _TrayCompactSwitch(
                            icon: AzadiIconId.killSwitch,
                            label: l10n.killSwitchTitle,
                            value: settings.killSwitchEnabled,
                            onChanged: settingsNotifier.setKillSwitchEnabled,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Footer (40px, matching Stitch h-10 with red Quit preserved)
            Container(
              key: const Key('tray_popover_footer'),
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: palette.canvasDeep,
                border: Border(
                  top: BorderSide(
                    color: palette.borderStrong.withValues(alpha: 0.60),
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      AzadiFormatters.localizeDigits(
                        isFa
                            ? 'نسخه ${BrandConstants.appVersion}'
                            : 'v${BrandConstants.appVersion}',
                        isFa: isFa,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: palette.textSub),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 2,
                    child: AzadiHoverRegion(
                      onTap: widget.onQuitRequested,
                      borderRadius: BorderRadius.circular(8),
                      builder: (context, hovered) => AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        decoration: BoxDecoration(
                          color: hovered
                              ? AzadiColors.statusError.withValues(alpha: 0.12)
                              : AzadiColors.statusError.withValues(alpha: 0.0),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const AzadiIcon(
                                AzadiIconId.logout,
                                size: 13,
                                color: AzadiColors.statusError,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                isFa
                                    ? 'خروج از آزادی وی‌پی‌ان'
                                    : 'Quit Azadi VPN',
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AzadiColors.statusError,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _TrayCopyIpButton extends StatelessWidget {
  const _TrayCopyIpButton({
    required this.copied,
    required this.tooltip,
    required this.connectedColor,
    required this.onTap,
  });

  final bool copied;
  final String tooltip;
  final Color connectedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Tooltip(
      message: tooltip,
      child: AzadiHoverRegion(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: hovered
                ? palette.cardSurfaceHover
                : palette.canvas.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: hovered
                  ? palette.accent.withValues(alpha: 0.50)
                  : palette.borderStrong,
            ),
          ),
          alignment: Alignment.center,
          child: AzadiIcon(
            copied ? AzadiIconId.check : AzadiIconId.copy,
            size: 13,
            color: copied
                ? connectedColor
                : (hovered ? palette.textMain : palette.iconDefault),
          ),
        ),
      ),
    );
  }
}

class _TrayHeaderIconBtn extends StatelessWidget {
  const _TrayHeaderIconBtn({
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
      child: AzadiHoverRegion(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: hovered ? palette.cardSurfaceHover : palette.cardSurface,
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
            color: hovered ? palette.textMain : palette.iconDefault,
          ),
        ),
      ),
    );
  }
}

class _TraySpeedCell extends StatelessWidget {
  const _TraySpeedCell({
    required this.label,
    required this.speed,
    required this.color,
    required this.icon,
  });

  final String label;
  final String speed;
  final Color color;
  final AzadiIconId icon;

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
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(fontSize: 11.5, color: palette.textSub),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  speed,
                  style: AzadiTypography.tabularMetricsStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
              ),
            ],
          ),
        ),
        AzadiIcon(icon, size: 15, color: color),
      ],
    );
  }
}

class _TrayQuickRelayOption extends StatelessWidget {
  const _TrayQuickRelayOption({
    required this.title,
    required this.selected,
    required this.pingMs,
    required this.isFa,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final int? pingMs;
  final bool isFa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? palette.activeTint
              : (hovered ? palette.softHover : palette.softHoverRest),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected || hovered
                      ? palette.textMain
                      : palette.textSub,
                ),
              ),
            ),
            if (pingMs != null)
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  AzadiFormatters.formatPingMs(pingMs!, isFa: isFa),
                  style: AzadiTypography.tabularMetricsStyle(
                    fontSize: 11.5,
                    color: AzadiFormatters.latencyColor(pingMs!, palette),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TrayCompactSwitch extends StatelessWidget {
  const _TrayCompactSwitch({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final AzadiIconId icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return SizedBox(
      height: 44,
      child: AzadiSurfaceCard(
        onTap: () => onChanged(!value),
        borderColor: palette.borderStrong,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Center(
          child: Row(
            children: [
              AzadiIcon(
                icon,
                size: 15,
                state: value ? AzadiIconState.active : AzadiIconState.inactive,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: palette.textMain,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              AzadiSwitchPill(
                value: value,
                onChanged: onChanged,
                semanticLabel: label,
                compact: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

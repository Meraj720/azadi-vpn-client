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
import '../shared/azadi_ui_primitives.dart';
import '../shared/vpn_connect_action.dart';
import '../theme/azadi_colors.dart';
import '../theme/azadi_typography.dart';
import '../widgets/connect_button/azadi_connect_button.dart';

/// Compact 372px Windows 11 System Tray Popover matching
/// `assets/ui-layouts/windows/*/azadi_vpn_system_tray_popover_*`
/// with miniature live Squircle button, exit IP, speed strip, Stage 1 drawer,
/// Local Proxy / System Proxy / TUN switcher, Smart Route, and Kill Switch.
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
  int _elapsedSeconds = 0;
  bool _drawerExpanded = false;
  bool _ipCopied = false;

  @override
  void initState() {
    super.initState();
    _syncClock(ref.read(vpnControllerProvider));
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  void _syncClock(VpnSessionState vpn) {
    _clockTimer?.cancel();
    if (vpn.isConnected && vpn.connectedAt != null) {
      _elapsedSeconds = DateTime.now().difference(vpn.connectedAt!).inSeconds;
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

  @override
  Widget build(BuildContext context) {
    ref.listen<VpnSessionState>(vpnControllerProvider, (_, next) {
      _syncClock(next);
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

    return Scaffold(
      backgroundColor: palette.canvas,
      body: Container(
        decoration: BoxDecoration(
          color: palette.canvas,
          border: Border.all(color: palette.borderSubtle),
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
                    color: palette.borderSubtle.withValues(alpha: 0.7),
                  ),
                ),
              ),
              child: Row(
                children: [
                  SvgPicture.asset(
                    AssetPaths.iconConnected,
                    width: 26,
                    height: 26,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      BrandConstants.appName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: palette.textMain,
                      ),
                    ),
                  ),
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
                                Text(
                                  statusTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    color: palette.textMain,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Directionality(
                                  textDirection: TextDirection.ltr,
                                  child: Row(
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
                                          color: AzadiFormatters.statusAccent(
                                            vpn.status,
                                            palette,
                                          ),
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
                                              color: palette.accent,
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
                                        color: palette.borderSubtle
                                            .withValues(alpha: 0.55),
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
                                            overflow: TextOverflow.ellipsis,
                                            style: (vpn.isConnected &&
                                                    telemetry.exitIp == null)
                                                ? TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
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
                                      InkWell(
                                        hoverColor: Colors.transparent,
                                        highlightColor: Colors.transparent,
                                        splashColor: Colors.transparent,
                                        onTap: () async {
                                          final ip = telemetry.exitIp;
                                          if (!vpn.isConnected || ip == null) {
                                            return;
                                          }
                                          await Clipboard.setData(
                                            ClipboardData(text: ip),
                                          );
                                          if (!mounted) return;
                                          setState(() => _ipCopied = true);
                                          Timer(
                                            const Duration(milliseconds: 1200),
                                            () {
                                              if (mounted) {
                                                setState(
                                                  () => _ipCopied = false,
                                                );
                                              }
                                            },
                                          );
                                        },
                                        child: AzadiIcon(
                                          _ipCopied
                                              ? AzadiIconId.check
                                              : AzadiIconId.copy,
                                          size: 14,
                                          color: _ipCopied
                                              ? AzadiColors.statusConnected
                                              : palette.iconDefault,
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
                    const SizedBox(height: 10),

                    // Live Speed Strip
                    AzadiSurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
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
                              color: AzadiColors.statusConnected,
                              icon: AzadiIconId.download,
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 28,
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            color: palette.borderSubtle,
                          ),
                          Expanded(
                            child: _TraySpeedCell(
                              label: isFa ? 'آپلود' : 'Upload',
                              speed: AzadiFormatters.formatSpeedBytesPerSec(
                                telemetry.upBytesPerSec,
                                isFa: isFa,
                                connected: vpn.isConnected,
                              ),
                              color: AzadiColors.statusInfo,
                              icon: AzadiIconId.upload,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Active Relay + Inline Quick Drawer
                    AzadiRelaySelectorCard(
                      compact: true,
                      expandedArrow: _drawerExpanded,
                      title: activeRelay.title,
                      subtitle: activeRelay.subtitle,
                      countryCode: activeRelay.countryCode,
                      pingMs: activeRelay.pingMs,
                      isFa: isFa,
                      onTap: () =>
                          setState(() => _drawerExpanded = !_drawerExpanded),
                    ),
                    if (_drawerExpanded) ...[
                      const SizedBox(height: 6),
                      AzadiSurfaceCard(
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          children: [
                            _TrayQuickRelayOption(
                              title: l10n.freePlanSmartTitle,
                              selected: settings.isSmartConnect,
                              pingMs: bestSmartConnectPingMs(relaysUi.pingsMs),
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
                              pingMs: relaysUi.pingsMs['aether_masque'] ??
                                  relaysUi.pingsMs['aether_wg'],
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
                              pingMs: relaysUi.pingsMs['global_reality'],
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
                                pingMs: relaysUi.pingsMs[r.id],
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
                    const SizedBox(height: 10),

                    // Mode Switcher
                    AzadiSegmentedControl<WindowsConnectionMode>(
                      height: 36,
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
                    const SizedBox(height: 10),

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

            // Footer (38px)
            Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: palette.canvasDeep,
                border: Border(
                  top: BorderSide(
                    color: palette.borderSubtle.withValues(alpha: 0.7),
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    AzadiFormatters.localizeDigits(
                      isFa
                          ? 'نسخه ${BrandConstants.appVersion}'
                          : 'v${BrandConstants.appVersion}',
                      isFa: isFa,
                    ),
                    style: TextStyle(fontSize: 11.5, color: palette.textSub),
                  ),
                  AzadiHoverRegion(
                    onTap: widget.onQuitRequested,
                    borderRadius: BorderRadius.circular(6),
                    builder: (context, hovered) => AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOut,
                      decoration: BoxDecoration(
                        color: hovered
                            ? AzadiColors.statusError.withValues(alpha: 0.12)
                            : AzadiColors.statusError.withValues(alpha: 0.0),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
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
                ],
              ),
            ),
          ],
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
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: hovered
                  ? palette.accent.withValues(alpha: 0.50)
                  : palette.borderSubtle,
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
    return AzadiSurfaceCard(
      onTap: () => onChanged(!value),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: Row(
        children: [
          AzadiIcon(
            icon,
            size: 16,
            state: value ? AzadiIconState.active : AzadiIconState.inactive,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: palette.textMain,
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
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/remote_config/update_service.dart';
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
import '../widgets/remote/announcement_banner_card.dart';
import '../widgets/remote/update_gate_widgets.dart';

/// Desktop Home workspace matching `assets/ui-layouts/windows/*/azadi_vpn_home_desktop_*`
/// tuned cleanly to fit inside `960×640` with live Clash API telemetry, Stage 1
/// transport readout, Windows `Local Proxy / System Proxy / TUN` switcher,
/// `Smart Route`, and `Kill Switch`.
class DesktopHomeScreen extends ConsumerStatefulWidget {
  const DesktopHomeScreen({
    super.key,
    required this.onOpenServers,
  });

  final VoidCallback onOpenServers;

  @override
  ConsumerState<DesktopHomeScreen> createState() => _DesktopHomeScreenState();
}

class _DesktopHomeScreenState extends ConsumerState<DesktopHomeScreen> {
  Timer? _tickTimer;
  Timer? _modeToastTimer;
  int _elapsedSeconds = 0;
  bool _optionalUpdateDismissed = false;
  bool _ipCopied = false;
  String? _modeToastTitle;
  String? _modeToastBody;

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
    _modeToastTimer?.cancel();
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

  void _showModeHint(WindowsConnectionMode mode, bool isFa) {
    _modeToastTimer?.cancel();
    setState(() {
      _modeToastTitle = switch (mode) {
        WindowsConnectionMode.tun => isFa ? 'حالت TUN' : 'TUN Mode',
        WindowsConnectionMode.systemProxy =>
          isFa ? 'پروکسی سیستم' : 'System Proxy Mode',
        WindowsConnectionMode.localProxy =>
          isFa ? 'پروکسی محلی' : 'Local Proxy Mode',
      };
      _modeToastBody = switch (mode) {
        WindowsConnectionMode.tun => isFa
            ? 'کارت شبکه مجازی تمام‌دستگاه — تمام ترافیک سیستم را امن عبور می‌دهد.'
            : 'Full-device virtual adapter — tunnels all system traffic securely.',
        WindowsConnectionMode.systemProxy => isFa
            ? 'پروکسی ویندوز را به‌صورت خودکار برای مرورگرها تنظیم می‌کند.'
            : 'Automatically configures Windows system proxy without UAC.',
        WindowsConnectionMode.localProxy => isFa
            ? 'پروکسی محلی روی پورت ۱۰۸۰۸ — فقط برای برنامه‌های تنظیم‌شده.'
            : 'Local SOCKS5/HTTP proxy on 127.0.0.1:10808.',
      };
    });
    _modeToastTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() {
          _modeToastTitle = null;
          _modeToastBody = null;
        });
      }
    });
  }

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
    final homeRelaySubtitle = homeRelay.subtitle;

    final announcements = ref
        .watch(activeAnnouncementsProvider)
        .where((a) => a.displayMode == AnnouncementDisplayMode.banner)
        .toList(growable: false);
    final updateEval = ref.watch(appUpdateEvaluationProvider);

    final statusAccent = AzadiFormatters.statusAccent(vpn.status, palette);
    final statusHeadline = switch (vpn.status) {
      VpnConnectionStatus.idle =>
        isFa ? 'برای اتصال روی برج آزادی کلیک کنید' : 'Click Azadi to Connect',
      VpnConnectionStatus.connecting =>
        isFa ? 'در حال برقراری تونل امن...' : 'Securing Tunnel...',
      VpnConnectionStatus.connected =>
        isFa ? 'اتصال امن برقرار است' : 'Protected & Encrypted',
      VpnConnectionStatus.error =>
        isFa ? 'اتصال برقرار نشد' : 'Connection Failed',
    };

    final displayIp = !vpn.isConnected
        ? '--.--.--.--'
        : (telemetry.ipMasked
            ? '•••.•••.•••.•••'
            : (telemetry.exitIp ?? (isFa ? 'در حال دریافت...' : 'Resolving...')));

    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final hasTopBanners = (!_optionalUpdateDismissed &&
                    updateEval.level == UpdateGateLevel.optional) ||
                announcements.isNotEmpty;
            final heroStageSize =
                constraints.maxHeight >= 640 ? 224.0 : 196.0;
            final minScrollableHeight =
                (hasTopBanners ? 530.0 : 385.0) + heroStageSize;
            final viewportHeight = math.max(
              constraints.maxHeight,
              minScrollableHeight,
            );
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: SizedBox(
                    height: (viewportHeight - 40).clamp(0.0, double.infinity),
                    child: Column(
                      children: [
                        if (hasTopBanners)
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

                        // Hero Squircle Stage centered in upper space
                        Expanded(
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                              AzadiConnectButton(
                                stageSize: heroStageSize,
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
                                  size: 22,
                                  color: statusAccent,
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
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: (vpn.isIdle || vpn.isConnected)
                                        ? palette.textMain
                                        : statusAccent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 28),
                            child: vpn.isConnected
                                ? Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          AzadiFormatters.formatDurationHms(
                                            _elapsedSeconds,
                                            isFa: isFa,
                                          ),
                                          style: AzadiTypography
                                              .sessionTimerStyle(
                                            isFa: isFa,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: statusAccent,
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
                                        Container(
                                          padding: const EdgeInsets.symmetric(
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
                                              color: palette.accent,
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
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                              color: statusAccent,
                                            ),
                                          )
                                        : const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Bottom 2-Section Control Dock (50/50 split matching Stitch 6 cols / 6 cols)
                      IntrinsicHeight(
                        key: const Key('desktop_home_bottom_dock'),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                          // Left/Start Telemetry + Edge-to-Edge Live Chart
                          Expanded(
                            flex: 1,
                            child: AzadiSurfaceCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  // IP Header row
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(
                                          color: palette.borderSubtle,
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
                                        const SizedBox(width: 10),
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
                                              textAlign: (vpn.isConnected &&
                                                      telemetry.exitIp ==
                                                          null &&
                                                      !telemetry.ipMasked)
                                                  ? TextAlign.start
                                                  : (isFa
                                                      ? TextAlign.right
                                                      : TextAlign.left),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: (vpn.isConnected &&
                                                      telemetry.exitIp ==
                                                          null &&
                                                      !telemetry.ipMasked)
                                                  ? TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w600,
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
                                        const SizedBox(width: 10),
                                        _MiniTelemetryIconButton(
                                          tooltip: telemetry.ipMasked
                                              ? (isFa ? 'نمایش IP' : 'Show IP')
                                              : (isFa ? 'مخفی کردن' : 'Hide IP'),
                                          icon: telemetry.ipMasked
                                              ? AzadiIconId.eyeOff
                                              : AzadiIconId.eye,
                                          onTap: () => ref
                                              .read(
                                                liveTrafficMonitorProvider
                                                    .notifier,
                                              )
                                              .toggleIpMask(),
                                        ),
                                        const SizedBox(width: 6),
                                        _MiniTelemetryIconButton(
                                          tooltip:
                                              isFa ? 'کپی آدرس IP' : 'Copy IP',
                                          icon: _ipCopied
                                              ? AzadiIconId.check
                                              : AzadiIconId.copy,
                                          iconColor: _ipCopied
                                              ? AzadiColors.statusConnected
                                              : null,
                                          onTap: () async {
                                            final val = telemetry.exitIp;
                                            if (!vpn.isConnected ||
                                                val == null) {
                                              return;
                                            }
                                            await Clipboard.setData(
                                              ClipboardData(text: val),
                                            );
                                            if (!mounted) return;
                                            setState(() => _ipCopied = true);
                                            Timer(
                                              const Duration(milliseconds: 1400),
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

                                  // Split Download / Upload metrics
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
                                          child: _DesktopSpeedMetricTile(
                                            label: isFa ? 'دانلود' : 'Download',
                                            speed: AzadiFormatters
                                                .formatSpeedBytesPerSec(
                                              telemetry.downBytesPerSec,
                                              isFa: isFa,
                                              connected: vpn.isConnected,
                                            ),
                                            total: AzadiFormatters.formatTotalBytes(
                                              telemetry.totalDownBytes,
                                              isFa: isFa,
                                              connected: vpn.isConnected,
                                            ),
                                            dotColor:
                                                AzadiColors.statusConnected,
                                            icon: AzadiIconId.download,
                                          ),
                                        ),
                                        Container(
                                          width: 1,
                                          height: 44,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          color: palette.borderSubtle,
                                        ),
                                        Expanded(
                                          child: _DesktopSpeedMetricTile(
                                            label: isFa ? 'آپلود' : 'Upload',
                                            speed: AzadiFormatters
                                                .formatSpeedBytesPerSec(
                                              telemetry.upBytesPerSec,
                                              isFa: isFa,
                                              connected: vpn.isConnected,
                                            ),
                                            total: AzadiFormatters.formatTotalBytes(
                                              telemetry.totalUpBytes,
                                              isFa: isFa,
                                              connected: vpn.isConnected,
                                            ),
                                            dotColor: AzadiColors.statusInfo,
                                            icon: AzadiIconId.upload,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  // Edge-to-Edge Live Throughput Chart
                                  AzadiBandwidthChart(
                                    samples: telemetry.history,
                                    connected: vpn.isConnected,
                                    height: 82,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),

                          // Right/End Relay Selector + Windows Mode Switcher + Quick Toggles
                          Expanded(
                            flex: 1,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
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
                                  onTap: widget.onOpenServers,
                                  onPingTap: vpn.isConnected
                                      ? () => unawaited(
                                            ref
                                                .read(
                                                  vpnControllerProvider.notifier,
                                                )
                                                .refreshLiveLatencyNow(
                                                  minInterval: const Duration(
                                                    milliseconds: 1500,
                                                  ),
                                                ),
                                          )
                                      : null,
                                  isRefreshingPing: vpn.isConnected &&
                                      vpn.isRefreshingLatency,
                                ),
                                const SizedBox(height: 10),

                                // Local Proxy | System Proxy | TUN Switcher
                                AzadiSegmentedControl<WindowsConnectionMode>(
                                  height: 42,
                                  expanded: true,
                                  filledActive: false,
                                  selectedValue: settings.windowsConnectionMode,
                                  onSelected: (mode) {
                                    unawaited(
                                      ref
                                          .read(vpnControllerProvider.notifier)
                                          .switchWindowsConnectionMode(mode),
                                    );
                                    _showModeHint(mode, isFa);
                                  },
                                  options: [
                                    (
                                      value: WindowsConnectionMode.localProxy,
                                      label:
                                          isFa ? 'پروکسی محلی' : 'Local Proxy',
                                    ),
                                    (
                                      value: WindowsConnectionMode.systemProxy,
                                      label: isFa
                                          ? 'پروکسی سیستم'
                                          : 'System Proxy',
                                    ),
                                    (
                                      value: WindowsConnectionMode.tun,
                                      label: 'TUN',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),

                                // Two Quick Switch Cards: Smart Route & Kill Switch
                                Row(
                                  children: [
                                    Expanded(
                                      child: _DesktopQuickSwitchCard(
                                        icon: AzadiIconId.smartRoute,
                                        title: isFa
                                            ? 'مسیریابی هوشمند'
                                            : 'Smart Route',
                                        subtitle: isFa
                                            ? 'عبور مستقیم ترافیک محلی'
                                            : 'Bypass local sites',
                                        value: settings.smartRouteEnabled,
                                        onChanged: settingsNotifier
                                            .setSmartRouteEnabled,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _DesktopQuickSwitchCard(
                                        icon: AzadiIconId.killSwitch,
                                        title: l10n.killSwitchTitle,
                                        subtitle: l10n.killSwitchSubtitle,
                                        value: settings.killSwitchEnabled,
                                        onChanged: settingsNotifier
                                            .setKillSwitchEnabled,
                                      ),
                                    ),
                                  ],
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
                ),
              ),
            );
          },
        ),

        // Floating Mode Guide Toast
        if (_modeToastTitle != null)
          PositionedDirectional(
            top: 16,
            end: 20,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: AzadiSurfaceCard(
                highlighted: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                backgroundColor: palette.cardHover,
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _modeToastTitle!,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: palette.textMain,
                            ),
                          ),
                          if (_modeToastBody != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              _modeToastBody!,
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.textSub,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() {
                        _modeToastTitle = null;
                        _modeToastBody = null;
                      }),
                      icon: const AzadiIcon(AzadiIconId.close, size: 15),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MiniTelemetryIconButton extends StatelessWidget {
  const _MiniTelemetryIconButton({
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
          duration: const Duration(milliseconds: 150),
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: palette.canvas.withValues(alpha: 0.7),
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
            color: hovered
                ? (iconColor ?? palette.textMain)
                : (iconColor ?? palette.iconDefault),
          ),
        ),
      ),
    );
  }
}

class _DesktopSpeedMetricTile extends StatelessWidget {
  const _DesktopSpeedMetricTile({
    required this.label,
    required this.speed,
    required this.total,
    required this.dotColor,
    required this.icon,
  });

  final String label;
  final String speed;
  final String total;
  final Color dotColor;
  final AzadiIconId icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: palette.textSub,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  speed,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzadiTypography.tabularMetricsStyle(
                    fontSize: 16,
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
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: palette.textSub,
                ),
              ),
            ],
          ),
        ),
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: dotColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: AzadiIcon(icon, size: 17, color: dotColor),
        ),
      ],
    );
  }
}

class _DesktopQuickSwitchCard extends StatelessWidget {
  const _DesktopQuickSwitchCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final AzadiIconId icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiSurfaceCard(
      onTap: () => onChanged(!value),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AzadiIcon(
                icon,
                size: 20,
                state: value ? AzadiIconState.active : AzadiIconState.inactive,
              ),
              AzadiSwitchPill(
                value: value,
                onChanged: onChanged,
                semanticLabel: title,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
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
              fontSize: 11.5,
              color: palette.textSub,
            ),
          ),
        ],
      ),
    );
  }
}

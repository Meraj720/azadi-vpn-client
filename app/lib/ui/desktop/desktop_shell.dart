import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/constants/brand_constants.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/remote_config/update_service.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_state.dart';
import '../../platform/window/window_bridge.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_dialogs.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_tower_painter.dart';
import '../shared/azadi_ui_primitives.dart';
import '../theme/azadi_colors.dart';
import 'desktop_close_confirmation_dialog.dart';

enum DesktopNavTab {
  home,
  servers,
  settings,
  logs,
  about,
}

/// Complete Windows 11 desktop shell matching Stitch (`244px <-> 72px`
/// collapsible sidebar, 60px draggable utility header, Donate/Alerts/Tray
/// Popover/Window controls, and 5 clean Stage 1 tabs).
class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({
    super.key,
    required this.selectedTab,
    required this.onSelectTab,
    required this.onReplaySplash,
    required this.onQuitRequested,
    required this.child,
  });

  final DesktopNavTab selectedTab;
  final ValueChanged<DesktopNavTab> onSelectTab;
  final VoidCallback onReplaySplash;
  final Future<void> Function() onQuitRequested;
  final Widget child;

  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell> {
  bool _sidebarCollapsed = false;
  bool _isMaximized = false;
  StreamSubscription<bool>? _maxSub;

  @override
  void initState() {
    super.initState();
    final bridge = ref.read(windowBridgeProvider);
    _isMaximized = bridge.isMaximized;
    _maxSub = bridge.maximizedChanges.listen((v) {
      if (mounted) setState(() => _isMaximized = v);
    });
  }

  @override
  void dispose() {
    _maxSub?.cancel();
    super.dispose();
  }

  String _pageTitle(DesktopNavTab tab, AppLocalizations l10n, bool isFa) {
    return switch (tab) {
      DesktopNavTab.home => l10n.navHome,
      DesktopNavTab.servers => isFa ? 'سرورها و مسیرها' : 'Servers',
      DesktopNavTab.settings => l10n.navSettings,
      DesktopNavTab.logs => isFa ? 'گزارش‌های زنده' : 'Logs',
      DesktopNavTab.about => isFa ? 'درباره Azadi VPN' : 'About',
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final l10n = AppLocalizations.of(context);
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final vpn = ref.watch(vpnControllerProvider);
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final hasNotifs = ref.watch(activeAnnouncementsProvider).isNotEmpty ||
        ref.watch(appUpdateEvaluationProvider).level !=
            UpdateGateLevel.upToDate;
    final windowBridge = ref.read(windowBridgeProvider);

    final navItems = <({
      DesktopNavTab tab,
      AzadiIconId? icon,
      String? stitchSvgBody,
      String label,
    })>[
      (
        tab: DesktopNavTab.home,
        icon: AzadiIconId.homePortal,
        stitchSvgBody: null,
        label: l10n.navHome,
      ),
      (
        tab: DesktopNavTab.servers,
        icon: AzadiIconId.serversGlobe,
        stitchSvgBody: null,
        label: isFa ? 'سرورها' : 'Servers',
      ),
      (
        tab: DesktopNavTab.settings,
        icon: AzadiIconId.settings,
        stitchSvgBody: null,
        label: l10n.navSettings,
      ),
      (
        tab: DesktopNavTab.logs,
        icon: null,
        stitchSvgBody: _stitchLogsSvgBody,
        label: isFa ? 'گزارش‌ها' : 'Logs',
      ),
      (
        tab: DesktopNavTab.about,
        icon: AzadiIconId.infoCircle,
        stitchSvgBody: null,
        label: isFa ? 'درباره ما' : 'About',
      ),
    ];

    final statusChipColor = AzadiFormatters.statusAccent(vpn.status, palette);
    final statusChipLabel = switch (vpn.status) {
      VpnConnectionStatus.connected => isFa ? 'محافظت‌شده' : 'Protected',
      VpnConnectionStatus.connecting => isFa ? 'در حال اتصال' : 'Connecting',
      VpnConnectionStatus.error => isFa ? 'خطای اتصال' : 'Error',
      VpnConnectionStatus.idle => isFa ? 'غیرمتصل' : 'Disconnected',
    };

    return Scaffold(
      backgroundColor: palette.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            color: palette.canvas,
            child: Row(
              children: [
                // Collapsible Desktop Sidebar (auto-places Left in EN / Right in FA)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  width: _sidebarCollapsed ? 72 : 244,
                  decoration: BoxDecoration(
                    color: palette.canvasDeep,
                    border: BorderDirectional(
                      end: BorderSide(color: palette.borderSubtle),
                    ),
                  ),
                  child: Column(
                    children: [
                      // Brand row (60px) — locked 38x38 icon across Collapse/Expand + proportional 24px Wordmark
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        height: 60,
                        padding: EdgeInsets.symmetric(
                          horizontal: _sidebarCollapsed ? 16.5 : 18,
                        ),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: palette.borderSubtle,
                            ),
                          ),
                        ),
                        alignment: Alignment.centerLeft,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 38,
                                height: 38,
                                child: CustomPaint(
                                  size: Size.square(38),
                                  painter: AzadiStaticLogoPainter(),
                                ),
                              ),
                              Expanded(
                                child: ClipRect(
                                  child: OverflowBox(
                                    alignment: Alignment.centerLeft,
                                    minWidth: 0,
                                    maxWidth: 170,
                                    minHeight: 0,
                                    maxHeight: 26,
                                    child: AnimatedOpacity(
                                      duration: const Duration(
                                        milliseconds: 140,
                                      ),
                                      curve: Curves.easeOut,
                                      opacity: _sidebarCollapsed ? 0.0 : 1.0,
                                      child: Padding(
                                        padding: const EdgeInsets.only(left: 10),
                                        child: CustomPaint(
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
                            ],
                          ),
                        ),
                      ),

                      // Primary 5-item navigation
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 16,
                          ),
                          children: [
                            for (final item in navItems) ...[
                              _SidebarNavButton(
                                icon: item.icon,
                                stitchSvgBody: item.stitchSvgBody,
                                label: item.label,
                                collapsed: _sidebarCollapsed,
                                active: widget.selectedTab == item.tab,
                                onTap: () => widget.onSelectTab(item.tab),
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                        ),
                      ),

                      // Free Plan • Pro coming soon Card (Stitch §12.1)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                        child: Tooltip(
                          message: isFa
                              ? 'طرح رایگان • نسخه حرفه‌ای در مرحله ۲ اضافه می‌شود'
                              : 'Free Plan • Stage 2 Pro tier coming soon',
                          child: AzadiHoverRegion(
                            onTap: () => _showPlanInfo(context, isFa),
                            borderRadius: BorderRadius.circular(12),
                            builder: (context, hovered) => AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              height: _sidebarCollapsed ? 48 : null,
                              padding: _sidebarCollapsed
                                  ? EdgeInsets.zero
                                  : const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: palette.cardSurface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: hovered
                                      ? palette.accent.withValues(alpha: 0.40)
                                      : palette.borderSubtle,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: _sidebarCollapsed
                                    ? MainAxisAlignment.center
                                    : MainAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: palette.activeTint,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Center(
                                      child: AzadiIcon(
                                        AzadiIconId.userAccount,
                                        size: 18,
                                        state: AzadiIconState.active,
                                      ),
                                    ),
                                  ),
                                  if (!_sidebarCollapsed) ...[
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            isFa ? 'طرح رایگان' : 'Free Plan',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: palette.textMain,
                                            ),
                                          ),
                                          Text(
                                            isFa
                                                ? 'نسخه حرفه‌ای به‌زودی'
                                                : 'Pro coming soon',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: palette.textSub,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Collapse / Expand Button (exact Stitch SVG)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: AzadiHoverRegion(
                          onTap: () => setState(
                            () => _sidebarCollapsed = !_sidebarCollapsed,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        builder: (context, hovered) => AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          curve: Curves.easeOut,
                          height: 42,
                          decoration: BoxDecoration(
                            color: hovered
                                ? palette.cardSurface
                                : palette.cardSurface.withValues(alpha: 0.0),
                            borderRadius: BorderRadius.circular(10),
                          ),
                            child: Row(
                              mainAxisAlignment: _sidebarCollapsed
                                  ? MainAxisAlignment.center
                                  : MainAxisAlignment.start,
                              children: [
                                if (!_sidebarCollapsed)
                                  const SizedBox(width: 12),
                                _StitchSvgIcon(
                                  svgBody: _sidebarCollapsed
                                      ? _stitchCollapseClosedSvgBody
                                      : _stitchCollapseOpenSvgBody,
                                  size: 20,
                                  color: hovered
                                      ? palette.textMain
                                      : palette.textSub,
                                  mirrorInRtl: true,
                                ),
                                if (!_sidebarCollapsed) ...[
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      isFa ? 'جمع کردن' : 'Collapse',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: hovered
                                            ? palette.textMain
                                            : palette.textSub,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Version Footer
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: palette.borderSubtle,
                            ),
                          ),
                        ),
                        child: Text(
                          AzadiFormatters.localizeDigits(
                            isFa
                                ? 'نسخه ${BrandConstants.appVersion}'
                                : 'v${BrandConstants.appVersion}',
                            isFa: isFa,
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textSub,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Main Content Area
                Expanded(
                  child: Column(
                    children: [
                      // Draggable Windows 11 Utility Header (60px)
                      Container(
                        height: 60,
                        decoration: BoxDecoration(
                          color: palette.canvas.withValues(alpha: 0.94),
                          border: Border(
                            bottom: BorderSide(
                              color: palette.borderSubtle,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onPanStart: (_) => windowBridge.startDragging(),
                                onDoubleTap: () =>
                                    windowBridge.toggleMaximizeWindow(),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          _pageTitle(
                                            widget.selectedTab,
                                            l10n,
                                            isFa,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w800,
                                            color: palette.textMain,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Container(
                                        height: 28,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 11,
                                        ),
                                        decoration: BoxDecoration(
                                          color: vpn.isIdle
                                              ? palette.cardSurface
                                              : statusChipColor
                                                  .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: vpn.isIdle
                                                ? palette.borderSubtle
                                                : statusChipColor
                                                    .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 7,
                                              height: 7,
                                              decoration: BoxDecoration(
                                                color: vpn.isIdle
                                                    ? palette.textMuted
                                                    : statusChipColor,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              statusChipLabel,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: vpn.isIdle
                                                    ? palette.textSub
                                                    : statusChipColor,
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

                            // Utility buttons
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 14),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AzadiDonatePillButton(
                                    label: isFa ? 'حمایت مالی' : 'Donate',
                                    onTap: () => launchSafeExternalHttpsUrl(
                                      remoteConfig.officialLinks.donate,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _HeaderIconSquareButton(
                                    tooltip:
                                        isFa ? 'اعلان‌ها' : 'Notifications',
                                    icon: AzadiIconId.bell,
                                    badgeDot: hasNotifs,
                                    onTap: () =>
                                        showAzadiNotificationsDialog(context),
                                  ),
                                  const SizedBox(width: 8),
                                  _HeaderIconSquareButton(
                                    tooltip: isFa
                                        ? 'تغییر به پنجره سینی سیستم'
                                        : 'System Tray Popover',
                                    icon: AzadiIconId.trayWindow,
                                    onTap: () => windowBridge.enterTrayPopover(),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 18,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    color: palette.borderSubtle,
                                  ),
                                  _WindowChromeControls(
                                    isFa: isFa,
                                    isMaximized: _isMaximized,
                                    onMinimize: windowBridge.minimizeWindow,
                                    onToggleMaximize:
                                        windowBridge.toggleMaximizeWindow,
                                    onClosePressed: () =>
                                        _handleClosePressed(context),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Active Desktop Screen
                      Expanded(child: widget.child),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AzadiDebugOverlayDock(onReplaySplash: widget.onReplaySplash),
        ],
      ),
    );
  }

  Future<void> _handleClosePressed(BuildContext context) async {
    final behavior = ref.read(settingsProvider).closeButtonBehavior;
    final windowBridge = ref.read(windowBridgeProvider);
    switch (behavior) {
      case CloseButtonBehavior.minimizeToTray:
        await windowBridge.hideToTray();
      case CloseButtonBehavior.quitCompletely:
        await widget.onQuitRequested();
      case CloseButtonBehavior.askEveryTime:
        if (!context.mounted) return;
        await showAzadiCloseConfirmationModal(
          context,
          ref,
          onMinimizeToTray: windowBridge.hideToTray,
          onQuitCompletely: widget.onQuitRequested,
        );
    }
  }

  Future<void> _showPlanInfo(BuildContext context, bool isFa) {
    final palette = context.azadiColors;
    final notifier = ref.read(settingsProvider.notifier);
    return showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: palette.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: palette.borderStrong),
        ),
        title: Text(
          isFa ? 'طرح رایگان (مرحله ۱)' : 'Free Plan (Stage 1)',
          style: TextStyle(color: palette.textMain, fontWeight: FontWeight.w700),
        ),
        content: Text(
          isFa
              ? 'شما از نسخه رایگان و متن‌باز Azadi VPN با زنجیره چندلایه خودکار استفاده می‌کنید. طرح حرفه‌ای با سرورهای اختصاصی در مرحله ۲ عرضه خواهد شد.'
              : 'You are using the free open-source Stage 1 edition powered by multi-core anti-censorship relays. Stage 2 Pro accounts & dedicated servers are coming soon.',
          style: TextStyle(color: palette.textSub, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () {
              final brightness = Theme.of(context).brightness;
              Navigator.of(context).pop();
              notifier.toggleTheme(resolvedBrightness: brightness);
            },
            child: Text(isFa ? 'تغییر تم' : 'Switch Theme'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(isFa ? 'متوجه شدم' : 'Got it'),
          ),
        ],
      ),
    );
  }
}

const String _stitchLogsSvgBody =
    '<path d="M7 3.5H14.5L19 8V18.5C19 19.6 18.1 20.5 17 20.5H7C5.9 20.5 5 19.6 5 18.5V5.5C5 4.4 5.9 3.5 7 3.5Z"/>'
    '<path d="M14 3.5V8.5H19"/>'
    '<path d="M8.5 12.5H15.5"/>'
    '<path d="M8.5 16H13.5"/>';

const String _stitchCollapseOpenSvgBody =
    '<rect x="3" y="4" width="18" height="16" rx="2.5"/>'
    '<path d="M9 4V20"/>'
    '<path d="M15.5 9.5L13 12L15.5 14.5"/>';

const String _stitchCollapseClosedSvgBody =
    '<rect x="3" y="4" width="18" height="16" rx="2.5"/>'
    '<path d="M9 4V20"/>'
    '<path d="M13.5 9.5L16 12L13.5 14.5"/>';

class _StitchSvgIcon extends StatelessWidget {
  const _StitchSvgIcon({
    required this.svgBody,
    required this.size,
    required this.color,
    this.mirrorInRtl = false,
  });

  final String svgBody;
  final double size;
  final Color color;
  final bool mirrorInRtl;

  @override
  Widget build(BuildContext context) {
    final hex =
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    Widget icon = SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
      'width="$size" height="$size" fill="none" stroke="$hex" stroke-width="1.75" '
      'stroke-linecap="round" stroke-linejoin="round">$svgBody</svg>',
      width: size,
      height: size,
    );
    if (mirrorInRtl && Directionality.of(context) == TextDirection.rtl) {
      icon = Transform.flip(flipX: true, child: icon);
    }
    return SizedBox(width: size, height: size, child: Center(child: icon));
  }
}

class _SidebarNavButton extends StatelessWidget {
  const _SidebarNavButton({
    required this.icon,
    required this.stitchSvgBody,
    required this.label,
    required this.collapsed,
    required this.active,
    required this.onTap,
  });

  final AzadiIconId? icon;
  final String? stitchSvgBody;
  final String label;
  final bool collapsed;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Tooltip(
      message: collapsed ? label : '',
      child: AzadiHoverRegion(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        builder: (context, hovered) {
          final bg = active
              ? palette.activeTint
              : (hovered
                  ? palette.cardSurface
                  : palette.cardSurface.withValues(alpha: 0.0));
          final fgColor = active
              ? palette.accent
              : (hovered ? palette.textMain : palette.textSub);

          return AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            height: 46,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (active)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      width: 4,
                      height: 24,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 12),
                  child: Row(
                    mainAxisAlignment: collapsed
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    children: [
                      if (stitchSvgBody != null)
                        _StitchSvgIcon(
                          svgBody: stitchSvgBody!,
                          size: 22,
                          color: fgColor,
                        )
                      else
                        AzadiIcon(
                          icon!,
                          size: 22,
                          color: fgColor,
                        ),
                      if (!collapsed) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w600,
                              color: fgColor,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HeaderIconSquareButton extends StatelessWidget {
  const _HeaderIconSquareButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.badgeDot = false,
  });

  final String tooltip;
  final AzadiIconId icon;
  final VoidCallback onTap;
  final bool badgeDot;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Tooltip(
      message: tooltip,
      child: AzadiHoverRegion(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: hovered ? palette.cardSurfaceHover : palette.cardSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: hovered
                  ? palette.ctaBackground.withValues(alpha: 0.50)
                  : palette.borderStrong,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              AzadiIcon(
                icon,
                size: 16,
                color: hovered ? palette.textMain : palette.iconDefault,
              ),
              if (badgeDot)
                PositionedDirectional(
                  top: 6,
                  end: 6,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: palette.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WindowChromeControls extends StatelessWidget {
  const _WindowChromeControls({
    required this.isFa,
    required this.isMaximized,
    required this.onMinimize,
    required this.onToggleMaximize,
    required this.onClosePressed,
  });

  final bool isFa;
  final bool isMaximized;
  final VoidCallback onMinimize;
  final VoidCallback onToggleMaximize;
  final VoidCallback onClosePressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ChromeGlyphButton(
          tooltip: isFa ? 'کوچک کردن' : 'Minimize',
          onTap: onMinimize,
          builder: (hovered) => CustomPaint(
            size: const Size(11, 11),
            painter: _WinChromePainter(
              kind: _WinChromeKind.minimize,
              color: hovered ? palette.textMain : palette.textSub,
            ),
          ),
        ),
        const SizedBox(width: 4),
        _ChromeGlyphButton(
          tooltip: isFa
              ? (isMaximized ? 'بازگردانی' : 'بزرگ کردن')
              : (isMaximized ? 'Restore' : 'Maximize'),
          onTap: onToggleMaximize,
          builder: (hovered) => CustomPaint(
            size: const Size(11, 11),
            painter: _WinChromePainter(
              kind: _WinChromeKind.maximize,
              color: hovered ? palette.textMain : palette.textSub,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Tooltip(
          message: isFa ? 'بستن' : 'Close',
          child: AzadiHoverRegion(
            onTap: onClosePressed,
            borderRadius: BorderRadius.circular(10),
            builder: (context, hovered) {
              final hoverRed = palette.isDark
                  ? AzadiColors.statusError
                  : const Color(0xFFDC2626);
              return AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOut,
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: hovered ? hoverRed : hoverRed.withValues(alpha: 0.0),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: AzadiIcon(
                  AzadiIconId.close,
                  size: 14,
                  color: hovered ? Colors.white : palette.textSub,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ChromeGlyphButton extends StatelessWidget {
  const _ChromeGlyphButton({
    required this.tooltip,
    required this.onTap,
    required this.builder,
  });

  final String tooltip;
  final VoidCallback onTap;
  final Widget Function(bool hovered) builder;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Tooltip(
      message: tooltip,
      child: AzadiHoverRegion(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: hovered ? palette.softHover : palette.softHoverRest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(child: builder(hovered)),
        ),
      ),
    );
  }
}

enum _WinChromeKind { minimize, maximize }

class _WinChromePainter extends CustomPainter {
  _WinChromePainter({required this.kind, required this.color});
  final _WinChromeKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.35
      ..style = PaintingStyle.stroke;
    if (kind == _WinChromeKind.minimize) {
      canvas.drawLine(
        Offset(1, size.height * 0.55),
        Offset(size.width - 1, size.height * 0.55),
        p,
      );
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
          const Radius.circular(1.5),
        ),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WinChromePainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}

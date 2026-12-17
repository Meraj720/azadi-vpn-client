import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/vpn/stage1_relays.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_routing_options.dart';
import '../../core/vpn/vpn_state.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';
import 'azadi_formatters.dart';
import 'azadi_ui_primitives.dart';
import 'country_flag_icon.dart';
import 'settings_components.dart';

String dpiNoiseDisplayLabel(DpiNoiseProfile profile, bool isFa) {
  return switch (profile) {
    DpiNoiseProfile.off => isFa ? 'خاموش (off)' : 'Off',
    DpiNoiseProfile.light => isFa ? 'سبک (light)' : 'Light',
    DpiNoiseProfile.firewall => isFa ? 'فایروال (firewall)' : 'Firewall (Default)',
    DpiNoiseProfile.balanced => isFa ? 'متعادل (balanced)' : 'Balanced',
    DpiNoiseProfile.gfw => 'GFW (Strict)',
    DpiNoiseProfile.aggressive => isFa ? 'تهاجمی (aggressive)' : 'Aggressive',
  };
}

String scanModeDisplayLabel(AetherScanMode mode, bool isFa) {
  return switch (mode) {
    AetherScanMode.turbo => isFa ? 'توربو (turbo • سریع)' : 'Turbo (Fastest)',
    AetherScanMode.balanced => isFa ? 'متعادل (balanced)' : 'Balanced',
    AetherScanMode.thorough => isFa ? 'عمیق (thorough)' : 'Thorough',
    AetherScanMode.verified => isFa ? 'تاییدشده (verified)' : 'Verified',
    AetherScanMode.ironclad => isFa ? 'آیرون‌کلد (ironclad)' : 'Ironclad',
  };
}

/// 4 filter tabs on Stitch v2 Servers screen (`Free` selected by default).
enum AzadiServersFilterTab {
  all,
  favorites,
  free,
  pro,
}

/// Stitch v2 Search input field shared across Desktop & Mobile Servers screens.
/// Uses the same outer `40px` `BoxDecoration` box as [AzadiServersFilterTabBar]
/// and [AzadiServersTestPingButton] so all 3 toolbar controls align to the pixel.
class AzadiServersSearchField extends StatefulWidget {
  const AzadiServersSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.width,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final double? width;

  @override
  State<AzadiServersSearchField> createState() =>
      _AzadiServersSearchFieldState();
}

class _AzadiServersSearchFieldState extends State<AzadiServersSearchField> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted && _focused != _focusNode.hasFocus) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final borderColor = _focused
        ? palette.accent
        : (_hovered
            ? palette.ctaBackground.withValues(alpha: 0.50)
            : palette.borderStrong);

    return MouseRegion(
      cursor: SystemMouseCursors.text,
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => _focusNode.requestFocus(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          width: widget.width,
          height: 40,
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: _focused ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(width: 12),
              AzadiIcon(
                AzadiIconId.search,
                size: 16,
                color: _focused ? palette.accent : palette.textSub,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Theme(
                    data: Theme.of(context).copyWith(
                      visualDensity: VisualDensity.standard,
                    ),
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focusNode,
                      onChanged: widget.onChanged,
                      maxLines: 1,
                      textAlignVertical: TextAlignVertical.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.25,
                        color: palette.textMain,
                      ),
                      decoration: InputDecoration.collapsed(
                        hintText: widget.hintText,
                        hintStyle: TextStyle(
                          fontSize: 13,
                          height: 1.25,
                          color: palette.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: widget.controller,
                builder: (context, value, _) {
                  if (value.text.isEmpty) {
                    return const SizedBox(width: 12);
                  }
                  return Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4, end: 6),
                    child: AzadiHoverRegion(
                      onTap: () {
                        widget.controller.clear();
                        widget.onChanged('');
                        _focusNode.requestFocus();
                      },
                      borderRadius: BorderRadius.circular(8),
                      builder: (context, closeHovered) => AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: closeHovered
                              ? palette.softHover
                              : palette.softHoverRest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: AzadiIcon(
                          AzadiIconId.close,
                          size: 13,
                          color:
                              closeHovered ? palette.textMain : palette.textSub,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stitch v2 4-tab filter bar (`All`, `Favorites`, `Free`, `Pro`).
class AzadiServersFilterTabBar extends StatelessWidget {
  const AzadiServersFilterTabBar({
    super.key,
    required this.selectedTab,
    required this.onSelected,
    this.expanded = false,
  });

  final AzadiServersFilterTab selectedTab;
  final ValueChanged<AzadiServersFilterTab> onSelected;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final tabs = <({AzadiServersFilterTab value, String label})>[
      (value: AzadiServersFilterTab.all, label: l10n.serversTabAll),
      (value: AzadiServersFilterTab.favorites, label: l10n.serversTabFavorites),
      (value: AzadiServersFilterTab.free, label: l10n.serversTabFree),
      (value: AzadiServersFilterTab.pro, label: l10n.serversTabPro),
    ];

    return Container(
      height: 40,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.cardSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.borderStrong),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            if (expanded)
              Expanded(
                child: _ServersFilterTabItem(
                  label: tabs[i].label,
                  selected: tabs[i].value == selectedTab,
                  expanded: true,
                  onTap: () => onSelected(tabs[i].value),
                ),
              )
            else
              _ServersFilterTabItem(
                label: tabs[i].label,
                selected: tabs[i].value == selectedTab,
                expanded: false,
                onTap: () => onSelected(tabs[i].value),
              ),
          ],
        ],
      ),
    );
  }
}

class _ServersFilterTabItem extends StatelessWidget {
  const _ServersFilterTabItem({
    required this.label,
    required this.selected,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool expanded;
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
        height: 32,
        padding: EdgeInsets.symmetric(horizontal: expanded ? 8 : 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? palette.ctaBackground
              : (hovered ? palette.softHover : palette.softHoverRest),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: selected
                ? palette.onCta
                : (hovered ? palette.textMain : palette.textSub),
          ),
        ),
      ),
    );
  }
}

/// Stitch v2 `Test Ping` button matching Desktop (`px-4`, `h-10`, `12px` radius)
/// and Mobile (`40x40` square icon button) specs across Dark and Light themes.
class AzadiServersTestPingButton extends StatelessWidget {
  const AzadiServersTestPingButton({
    super.key,
    required this.isPinging,
    required this.onPressed,
    this.compact = false,
  });

  final bool isPinging;
  final VoidCallback? onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final label =
        isPinging ? l10n.serversTestingPingButton : l10n.serversTestPingButton;

    final button = AzadiHoverRegion(
      onTap: isPinging ? null : onPressed,
      borderRadius: BorderRadius.circular(12),
      builder: (context, hovered) {
        final fg = (hovered && !isPinging) ? palette.textMain : palette.textSub;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          height: 40,
          width: compact ? 40 : null,
          padding:
              compact ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: (hovered && !isPinging)
                  ? palette.ctaBackground.withValues(alpha: 0.50)
                  : palette.borderStrong,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isPinging)
                SizedBox(
                  width: compact ? 18 : 16,
                  height: compact ? 18 : 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fg,
                  ),
                )
              else
                AzadiIcon(
                  AzadiIconId.refreshPing,
                  size: compact ? 18 : 16,
                  color: fg,
                ),
              if (!compact) ...[
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );

    return compact ? Tooltip(message: label, child: button) : button;
  }
}

/// Stitch v2 3-mode **Free Plan** selector (`Smart Connect` -> `Turbo` -> `Global`)
/// with live measured ping capsules (`-- ms` before probe) and automatic reconnect.
class AzadiFreePlanCardsSection extends ConsumerWidget {
  const AzadiFreePlanCardsSection({
    super.key,
    this.compact = false,
    this.searchQuery = '',
    this.onUpgradeToPro,
    this.showSectionHeader = false,
    this.showEmptySearchCard = true,
  });

  final bool compact;
  final String searchQuery;
  final VoidCallback? onUpgradeToPro;
  final bool showSectionHeader;
  final bool showEmptySearchCard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final vpn = ref.watch(vpnControllerProvider);
    final vpnCtrl = ref.read(vpnControllerProvider.notifier);
    final relaysUi = ref.watch(stage1RelaysProvider);

    final isEmergency = settings.preferredRelayId.startsWith('emergency:');
    final isSmart = !isEmergency && settings.isSmartConnect;
    final isTurbo = !isEmergency && settings.isTurboMode;
    final isGlobal = !isEmergency && settings.isGlobalAntiSanction;

    final rawTurboPing =
        relaysUi.pingsMs['aether_masque'] ?? relaysUi.pingsMs['aether_wg'];
    final rawGlobalPing = relaysUi.pingsMs['global_reality'];
    final rawSmartPing = bestSmartConnectPingMs(relaysUi.pingsMs);

    final livePing = vpn.isConnected ? vpn.latencyMs : null;
    final smartPing = (vpn.isConnected && isSmart) ? livePing : rawSmartPing;
    final turboPing = (vpn.isConnected && isTurbo) ? livePing : rawTurboPing;
    final globalPing = (vpn.isConnected && isGlobal) ? livePing : rawGlobalPing;

    final normalizedQuery = searchQuery.trim().toLowerCase();
    bool matchesMode(String title, String badge, String subtitle) {
      if (normalizedQuery.isEmpty) return true;
      return title.toLowerCase().contains(normalizedQuery) ||
          badge.toLowerCase().contains(normalizedQuery) ||
          subtitle.toLowerCase().contains(normalizedQuery);
    }

    final showSmart = matchesMode(
      l10n.freePlanSmartTitle,
      l10n.freePlanSmartBadge,
      l10n.freePlanSmartSubtitle,
    );
    final showTurbo = matchesMode(
      l10n.freePlanTurboTitle,
      l10n.freePlanTurboBadge,
      l10n.freePlanTurboSubtitle,
    );
    final showGlobal = matchesMode(
      l10n.freePlanGlobalTitle,
      l10n.freePlanGlobalBadge,
      l10n.freePlanGlobalSubtitle,
    );

    if (!showSmart && !showTurbo && !showGlobal) {
      if (!showEmptySearchCard) {
        return const SizedBox.shrink();
      }
      return AzadiSurfaceCard(
        padding: EdgeInsets.all(compact ? 20 : 24),
        child: Center(
          child: Text(
            l10n.serversEmptyFreeSearch,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: palette.textSub,
            ),
          ),
        ),
      );
    }

    Widget buildSmartCard() => _FreePlanOptionCard(
          key: const ValueKey<String>('free_plan_smart'),
          compact: compact,
          selected: isSmart,
          primaryBadge: true,
          title: l10n.freePlanSmartTitle,
          badgeLabel: l10n.freePlanSmartBadge,
          subtitle: l10n.freePlanSmartSubtitle,
          pingMs: smartPing,
          isRefreshingPing:
              vpn.isConnected && isSmart && vpn.isRefreshingLatency,
          isFa: isFa,
          iconBuilder: (color) => AzadiIcon(
            AzadiIconId.smartConnect,
            size: compact ? 18 : 20,
            color: color,
          ),
          onTap: () => vpnCtrl.switchFreeRouteMode(AzadiRouteMode.smartConnect),
        );

    final showLiveWarpStage = vpn.isConnecting &&
        (vpn.warpStage == WarpConnectionStage.scanningEndpoints ||
            vpn.warpStage == WarpConnectionStage.quickReconnecting);

    Widget buildTurboCard() => _FreePlanOptionCard(
          key: const ValueKey<String>('free_plan_turbo'),
          compact: compact,
          selected: isTurbo,
          primaryBadge: false,
          title: l10n.freePlanTurboTitle,
          badgeLabel: l10n.freePlanTurboBadge,
          subtitle: l10n.freePlanTurboSubtitle,
          pingMs: turboPing,
          isRefreshingPing:
              vpn.isConnected && isTurbo && vpn.isRefreshingLatency,
          isFa: isFa,
          statusPill: showLiveWarpStage
              ? AzadiWarpStatusPill(
                  warpStage: vpn.warpStage,
                  isFa: isFa,
                  compact: true,
                )
              : null,
          iconBuilder: (color) => AzadiWarpEmblemIcon(
            size: compact ? 18 : 20,
            color: color,
          ),
          onTap: () => vpnCtrl.switchFreeRouteMode(AzadiRouteMode.autoDirect),
        );

    Widget buildGlobalCard() => _FreePlanOptionCard(
          key: const ValueKey<String>('free_plan_global'),
          compact: compact,
          selected: isGlobal,
          primaryBadge: false,
          title: l10n.freePlanGlobalTitle,
          badgeLabel: l10n.freePlanGlobalBadge,
          subtitle: l10n.freePlanGlobalSubtitle,
          pingMs: globalPing,
          isRefreshingPing:
              vpn.isConnected && isGlobal && vpn.isRefreshingLatency,
          isFa: isFa,
          iconBuilder: (color) => AzadiIcon(
            AzadiIconId.serversGlobe,
            size: compact ? 18 : 20,
            color: color,
          ),
          onTap: () =>
              vpnCtrl.switchFreeRouteMode(AzadiRouteMode.globalReality),
        );

    final gap = compact ? 10.0 : 12.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showSectionHeader)
          Padding(
            padding: const EdgeInsets.only(bottom: 10, left: 2, right: 2),
            child: Row(
              children: [
                const AzadiIcon(
                  AzadiIconId.shieldProtected,
                  size: 17,
                  state: AzadiIconState.active,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.freePlanSectionTitle,
                  style: TextStyle(
                    fontSize: compact ? 14 : 15,
                    fontWeight: FontWeight.w800,
                    color: palette.textMain,
                  ),
                ),
              ],
            ),
          ),
        if (showSmart) buildSmartCard(),
        if (showSmart && (showTurbo || showGlobal)) SizedBox(height: gap),
        if (compact) ...[
          if (showTurbo) buildTurboCard(),
          if (showTurbo && showGlobal) SizedBox(height: gap),
          if (showGlobal) buildGlobalCard(),
        ] else if (showTurbo && showGlobal)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: buildTurboCard()),
                SizedBox(width: gap),
                Expanded(child: buildGlobalCard()),
              ],
            ),
          )
        else ...[
          if (showTurbo) buildTurboCard(),
          if (showGlobal) buildGlobalCard(),
        ],
        if (onUpgradeToPro != null) ...[
          SizedBox(height: gap),
          _ProFeaturesTeaserCard(
            compact: compact,
            onTap: onUpgradeToPro!,
          ),
        ],
      ],
    );
  }
}

class _FreePlanOptionCard extends StatelessWidget {
  const _FreePlanOptionCard({
    super.key,
    required this.compact,
    required this.selected,
    required this.primaryBadge,
    required this.title,
    required this.badgeLabel,
    required this.subtitle,
    required this.pingMs,
    required this.isFa,
    required this.iconBuilder,
    required this.onTap,
    this.isRefreshingPing = false,
    this.statusPill,
  });

  final bool compact;
  final bool selected;
  final bool primaryBadge;
  final String title;
  final String badgeLabel;
  final String subtitle;
  final int? pingMs;
  final bool isFa;
  final Widget Function(Color color) iconBuilder;
  final VoidCallback onTap;
  final bool isRefreshingPing;
  final Widget? statusPill;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final badgeBg = primaryBadge
        ? palette.activeCardSurface
        : palette.cardHover.withValues(alpha: palette.isDark ? 0.55 : 0.70);
    final badgeBorder = primaryBadge
        ? palette.activeCardBorder
        : palette.borderStrong;
    final badgeFg = primaryBadge ? palette.accent : palette.textSub;

    final iconBox = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      width: compact ? 36 : 44,
      height: compact ? 36 : 44,
      decoration: BoxDecoration(
        color: palette.cardHover.withValues(alpha: palette.isDark ? 0.65 : 0.8),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: selected ? palette.activeCardBorder : palette.borderStrong,
        ),
      ),
      child: Center(
        child: iconBuilder(selected ? palette.accent : palette.textSub),
      ),
    );

    final badgePill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: badgeBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: badgeBorder),
      ),
      child: Text(
        badgeLabel,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: badgeFg,
        ),
      ),
    );

    final radioCircle = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? palette.ctaBackground : palette.canvas,
        border: Border.all(
          color: selected ? palette.ctaBackground : palette.borderStrong,
          width: 1.5,
        ),
      ),
      child: selected
          ? Center(
              child: AzadiIcon(
                AzadiIconId.check,
                size: 12,
                color: palette.onCta,
              ),
            )
          : null,
    );

    final pingPill = AzadiLatencyCapsule(
      pingMs: pingMs,
      isFa: isFa,
      isRefreshing: isRefreshingPing,
    );

    if (compact) {
      return AzadiSurfaceCard(
        highlighted: selected,
        backgroundColor:
            selected ? palette.activeCardSurface : palette.cardSurface,
        borderColor: selected ? palette.activeCardBorder : palette.borderStrong,
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                iconBox,
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: palette.textMain,
                        ),
                      ),
                      badgePill,
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                pingPill,
                const SizedBox(width: 8),
                radioCircle,
              ],
            ),
            const SizedBox(height: 10),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.48,
                color: palette.textSub,
              ),
            ),
            if (statusPill != null) ...[
              const SizedBox(height: 8),
              statusPill!,
            ],
          ],
        ),
      );
    }

    return AzadiSurfaceCard(
      highlighted: selected,
      backgroundColor:
          selected ? palette.activeCardSurface : palette.cardSurface,
      borderColor: selected ? palette.activeCardBorder : palette.borderStrong,
      padding: const EdgeInsets.all(18),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: iconBox,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: palette.textMain,
                      ),
                    ),
                    badgePill,
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: palette.textSub,
                  ),
                ),
                if (statusPill != null) ...[
                  const SizedBox(height: 8),
                  statusPill!,
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              pingPill,
              const SizedBox(width: 10),
              radioCircle,
            ],
          ),
        ],
      ),
    );
  }
}

class _ProFeaturesTeaserCard extends StatelessWidget {
  const _ProFeaturesTeaserCard({
    required this.compact,
    required this.onTap,
  });

  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;

    final crownBox = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: palette.activeTint,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.activeBorder),
      ),
      child: Center(
        child: AzadiIcon(
          AzadiIconId.proCrown,
          size: 18,
          color: palette.accent,
        ),
      ),
    );

    final ctaButton = AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: hovered
              ? palette.ctaBackground.withValues(alpha: 0.90)
              : palette.ctaBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              l10n.proTeaserButton,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: palette.onCta,
              ),
            ),
            const SizedBox(width: 6),
            AzadiIcon(
              AzadiIconId.chevronForward,
              size: 14,
              color: palette.onCta,
            ),
          ],
        ),
      ),
    );

    return AzadiSurfaceCard(
      backgroundColor: palette.cardSurface.withValues(
        alpha: palette.isDark ? 0.65 : 0.95,
      ),
      borderColor: palette.borderStrong,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 18,
        vertical: 14,
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    crownBox,
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.proTeaserTitle,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: palette.textMain,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.proTeaserSubtitle,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textSub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ctaButton,
              ],
            )
          : Row(
              children: [
                crownBox,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.proTeaserTitle,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: palette.textMain,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.proTeaserSubtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSub,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ctaButton,
              ],
            ),
    );
  }
}

/// Stage 1 clean Empty State shown under the `Favorites` filter tab before Pro
/// per-country nodes unlock in Stage 2.
class AzadiServersFavoritesEmptyCard extends StatelessWidget {
  const AzadiServersFavoritesEmptyCard({
    super.key,
    required this.onViewFreeModes,
    this.compact = false,
  });

  final VoidCallback onViewFreeModes;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    return AzadiSurfaceCard(
      borderColor: palette.borderStrong,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 18 : 28,
        vertical: compact ? 26 : 34,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: palette.cardHover.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.borderStrong),
            ),
            child: Center(
              child: AzadiIcon(
                AzadiIconId.starFavorite,
                size: 22,
                color: palette.accent,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.serversFavoritesEmptyTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: palette.textMain,
            ),
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              l10n.serversFavoritesEmptySubtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: palette.textSub,
              ),
            ),
          ),
          const SizedBox(height: 16),
          AzadiHoverRegion(
            onTap: onViewFreeModes,
            borderRadius: BorderRadius.circular(12),
            builder: (context, hovered) => AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: hovered ? palette.softHover : palette.canvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.borderStrong),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AzadiIcon(
                    AzadiIconId.smartConnect,
                    size: 15,
                    color: palette.accent,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l10n.serversViewFreeModesButton,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: palette.textMain,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Stage 2 `Pro Countries` Accordion grouped by region with clean flags and
/// subtle lock/Pro indicators (non-disruptive notice only, zero fake checkout).
class AzadiProLocationsCard extends StatefulWidget {
  const AzadiProLocationsCard({
    super.key,
    this.compact = false,
    this.searchQuery = '',
    this.showEmptySearchCard = true,
    this.collapsible = false,
    this.initiallyExpanded = true,
  });

  final bool compact;
  final String searchQuery;
  final bool showEmptySearchCard;
  final bool collapsible;
  final bool initiallyExpanded;

  @override
  State<AzadiProLocationsCard> createState() => _AzadiProLocationsCardState();
}

class _AzadiProLocationsCardState extends State<AzadiProLocationsCard> {
  static const Set<String> _europeCodes = <String>{'DE', 'NL', 'GB', 'FR', 'FI'};

  String? _selectedProNotice;
  Timer? _noticeTimer;
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = !widget.collapsible || widget.initiallyExpanded;
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    super.dispose();
  }

  void _showProNotice(String countryName, AppLocalizations l10n) {
    _noticeTimer?.cancel();
    setState(() {
      _selectedProNotice = l10n.proComingSoonNotice(countryName);
    });
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() => _selectedProNotice = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';

    final q = widget.searchQuery.trim().toLowerCase();
    final filteredLocations = q.isEmpty
        ? AzadiCountries.proLocations
        : AzadiCountries.proLocations
            .where((c) =>
                c.nameEn.toLowerCase().contains(q) ||
                c.nameFa.toLowerCase().contains(q) ||
                c.code.toLowerCase().contains(q))
            .toList(growable: false);

    if (filteredLocations.isEmpty) {
      if (!widget.showEmptySearchCard) {
        return const SizedBox.shrink();
      }
      return AzadiSurfaceCard(
        borderColor: palette.borderStrong,
        padding: EdgeInsets.all(widget.compact ? 20 : 24),
        child: Center(
          child: Text(
            l10n.serversEmptyAllSearch,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: palette.textSub,
            ),
          ),
        ),
      );
    }

    final isExpanded = !widget.collapsible || _expanded || q.isNotEmpty;
    final europeLocations = filteredLocations
        .where((c) => _europeCodes.contains(c.code))
        .toList(growable: false);
    final otherLocations = filteredLocations
        .where((c) => !_europeCodes.contains(c.code))
        .toList(growable: false);

    Widget buildRegionGrid(
      String regionTitle,
      List<AzadiCountryOption> items,
    ) {
      if (items.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            regionTitle,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: palette.textMuted,
              letterSpacing: isFa ? 0.0 : 0.4,
            ),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = widget.compact
                  ? (constraints.maxWidth >= 360 ? 2 : 1)
                  : (constraints.maxWidth >= 640
                      ? 4
                      : (constraints.maxWidth >= 420 ? 3 : 2));
              const spacing = 8.0;
              final tileWidth =
                  ((constraints.maxWidth - spacing * (cols - 1)) / cols)
                      .clamp(120.0, 420.0);
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final c in items)
                    SizedBox(
                      width: tileWidth,
                      child: _ProLocationTile(
                        countryCode: c.code,
                        countryName: isFa ? c.nameFa : c.nameEn,
                        proBadge: l10n.proBadge,
                        compact: widget.compact,
                        onTap: () => _showProNotice(
                          isFa ? c.nameFa : c.nameEn,
                          l10n,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      );
    }

    final headerRow = Row(
      children: [
        const AzadiIcon(
          AzadiIconId.proCrown,
          size: 18,
          state: AzadiIconState.active,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            l10n.proLocationsSectionTitle,
            style: TextStyle(
              fontSize: widget.compact ? 14.5 : 15,
              fontWeight: FontWeight.w800,
              color: palette.textMain,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: palette.activeTint,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: palette.activeBorder),
          ),
          child: Text(
            l10n.proComingSoonBadge,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: palette.accent,
            ),
          ),
        ),
        if (widget.collapsible) ...[
          const SizedBox(width: 8),
          AnimatedRotation(
            turns: isExpanded ? 0.5 : 0.0,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: AzadiIcon(
              AzadiIconId.chevronDown,
              size: 16,
              color: palette.textSub,
            ),
          ),
        ],
      ],
    );

    return AzadiSurfaceCard(
      key: const Key('pro_countries_accordion'),
      borderColor: palette.borderStrong,
      padding: EdgeInsets.all(widget.compact ? 14 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.collapsible)
            AzadiHoverRegion(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: BorderRadius.circular(10),
              builder: (context, hovered) => AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: hovered ? palette.softHover : palette.softHoverRest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: headerRow,
              ),
            )
          else
            headerRow,
          if (isExpanded) ...[
            const SizedBox(height: 6),
            Text(
              l10n.proLocationsSubtitle,
              style: TextStyle(
                fontSize: widget.compact ? 11.5 : 12.5,
                height: 1.45,
                color: palette.textSub,
              ),
            ),
            if (_selectedProNotice != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: palette.activeTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.activeBorder),
                ),
                child: Row(
                  children: [
                    const AzadiIcon(
                      AzadiIconId.infoCircle,
                      size: 16,
                      state: AzadiIconState.active,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _selectedProNotice!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textMain,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (europeLocations.isNotEmpty)
              buildRegionGrid(
                isFa ? 'اروپا' : 'EUROPE',
                europeLocations,
              ),
            if (europeLocations.isNotEmpty && otherLocations.isNotEmpty)
              const SizedBox(height: 12),
            if (otherLocations.isNotEmpty)
              buildRegionGrid(
                isFa ? 'آمریکا و آسیا' : 'AMERICAS & ASIA',
                otherLocations,
              ),
          ],
        ],
      ),
    );
  }
}

class _ProLocationTile extends StatelessWidget {
  const _ProLocationTile({
    required this.countryCode,
    required this.countryName,
    required this.proBadge,
    required this.onTap,
    this.compact = false,
  });

  final String countryCode;
  final String countryName;
  final String proBadge;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: hovered ? palette.canvasHover : palette.canvas,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: hovered
                ? palette.accent.withValues(alpha: 0.45)
                : palette.borderStrong,
          ),
        ),
        child: Row(
          children: [
            CountryFlagIcon(
              countryCode: countryCode,
              size: 28,
              borderRadius: 7,
              iconColor: palette.iconDefault,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                countryName,
                maxLines: compact ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textMain,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: palette.cardSurface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: palette.borderStrong),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AzadiIcon(
                    AzadiIconId.lockSecure,
                    size: 10,
                    color: palette.textSub,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    proBadge,
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: palette.textSub,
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

/// Collapsible Advanced Anti-Censorship settings card (collapsed by default).
class AzadiAntiCensorshipSettingsCard extends ConsumerStatefulWidget {
  const AzadiAntiCensorshipSettingsCard({
    super.key,
    required this.onBeforeAction,
    this.asBottomSheet = false,
  });

  final VoidCallback onBeforeAction;
  final bool asBottomSheet;

  @override
  ConsumerState<AzadiAntiCensorshipSettingsCard> createState() =>
      _AzadiAntiCensorshipSettingsCardState();
}

class _AzadiAntiCensorshipSettingsCardState
    extends ConsumerState<AzadiAntiCensorshipSettingsCard> {
  bool _expanded = false;

  Widget _divider(AzadiPaletteExtension p) => Divider(
        height: 1,
        thickness: 1,
        color: p.borderStrong.withValues(alpha: 0.60),
      );

  Future<void> _showTextEditModal({
    required BuildContext context,
    required String title,
    required String subtitle,
    required String initialValue,
    required String hint,
    required ValueChanged<String> onSave,
    int maxLines = 1,
    TextInputType keyboardType = TextInputType.text,
  }) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: initialValue);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final palette = ctx.azadiColors;
        return AlertDialog(
          backgroundColor: palette.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: palette.borderStrong),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const AzadiIcon(AzadiIconId.close, size: 16),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12.5, color: palette.textSub),
                ),
                const SizedBox(height: 12),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: controller,
                    maxLines: maxLines,
                    minLines: maxLines > 1 ? 3 : 1,
                    keyboardType: keyboardType,
                    style: const TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 12.5,
                    ),
                    decoration: InputDecoration(
                      hintText: hint,
                      hintStyle: TextStyle(fontSize: 12, color: palette.textMuted),
                      filled: true,
                      fillColor: palette.canvas,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: palette.borderSubtle),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: palette.accent),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.closeConfirmCancelButton),
            ),
            FilledButton(
              onPressed: () {
                onSave(controller.text);
                Navigator.of(ctx).pop();
              },
              child: Text(
                Localizations.localeOf(ctx).languageCode == 'fa'
                    ? 'ذخیره'
                    : 'Save',
              ),
            ),
          ],
        );
      },
    );
    controller.dispose();
  }

  Future<void> _showFragmentTuningModal({
    required BuildContext context,
    required String initialSize,
    required String initialDelay,
    required void Function(String size, String delay) onSave,
  }) async {
    final l10n = AppLocalizations.of(context);
    final sizeCtrl = TextEditingController(text: initialSize);
    final delayCtrl = TextEditingController(text: initialDelay);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final palette = ctx.azadiColors;
        return AlertDialog(
          backgroundColor: palette.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: palette.borderStrong),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.tlsFragmentTitle,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const AzadiIcon(AzadiIconId.close, size: 16),
              ),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.tlsFragmentSizeLabel,
                        style: TextStyle(fontSize: 12, color: palette.textSub),
                      ),
                      const SizedBox(height: 6),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: sizeCtrl,
                          style: const TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 12.5,
                          ),
                          decoration: InputDecoration(
                            hintText: '8-16',
                            filled: true,
                            fillColor: palette.canvas,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  BorderSide(color: palette.borderSubtle),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: palette.accent),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.tlsFragmentDelayLabel,
                        style: TextStyle(fontSize: 12, color: palette.textSub),
                      ),
                      const SizedBox(height: 6),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: delayCtrl,
                          style: const TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 12.5,
                          ),
                          decoration: InputDecoration(
                            hintText: '2-10',
                            filled: true,
                            fillColor: palette.canvas,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  BorderSide(color: palette.borderSubtle),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: palette.accent),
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
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.closeConfirmCancelButton),
            ),
            FilledButton(
              onPressed: () {
                onSave(sizeCtrl.text, delayCtrl.text);
                Navigator.of(ctx).pop();
              },
              child: Text(
                Localizations.localeOf(ctx).languageCode == 'fa'
                    ? 'ذخیره'
                    : 'Save',
              ),
            ),
          ],
        );
      },
    );
    sizeCtrl.dispose();
    delayCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final vpn = ref.watch(vpnControllerProvider);
    final canRescanGateway = vpn.isConnected &&
        settings.routeMode != AzadiRouteMode.globalReality &&
        !settings.preferredRelayId.startsWith('emergency:');

    final summaryBadge =
        '${settings.aetherScanMode.cliValue} • ${settings.dpiNoise.cliValue}';

    return AzadiSurfaceCard(
      padding: EdgeInsets.zero,
      borderColor: palette.borderStrong,
      child: Column(
        children: [
          AzadiHoverRegion(
            onTap: () {
              widget.onBeforeAction();
              setState(() => _expanded = !_expanded);
            },
            builder: (context, hovered) => AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              color: hovered ? palette.softHover : palette.softHoverRest,
              constraints: const BoxConstraints(minHeight: 60),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  AzadiIcon(
                    AzadiIconId.shieldProtected,
                    size: 20,
                    color: palette.textSub,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          l10n.antiCensorshipSectionTitle,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: palette.textMain,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isFa
                              ? 'نویز DPI، اسکن گیت‌وی، TLS Fragment، ECH، MTU و پروکسی'
                              : 'DPI noise, scan profile, TLS fragment, ECH, IP & MTU',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _MonoBadge(label: summaryBadge),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: _expanded ? (isFa ? -0.25 : 0.25) : 0.0,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    child: AzadiIcon(
                      AzadiIconId.chevronForward,
                      size: 16,
                      color: palette.textSub,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            _divider(palette),
            // DPI Noise (--noize)
            _AntiCensorshipRow(
              icon: AzadiIconId.protocolKey,
              title: l10n.dpiNoiseTitle,
              subtitle: l10n.dpiNoiseSubtitle,
              onTap: () {
                widget.onBeforeAction();
                showSettingsChoiceModal<DpiNoiseProfile>(
                  context: context,
                  title: l10n.dpiNoiseTitle,
                  selectedValue: settings.dpiNoise,
                  onSelected: notifier.setDpiNoise,
                  asBottomSheet: widget.asBottomSheet,
                  options: [
                    for (final p in DpiNoiseProfile.values)
                      (
                        value: p,
                        label: dpiNoiseDisplayLabel(p, isFa),
                        description: '--noize ${p.cliValue}',
                      ),
                  ],
                );
              },
              trailing: _MinimalValueChevron(
                label: settings.dpiNoise.cliValue,
              ),
            ),
            _divider(palette),

            // Scan Profile (--scan)
            _AntiCensorshipRow(
              icon: AzadiIconId.search,
              title: l10n.scanProfileTitle,
              subtitle: l10n.scanProfileSubtitle,
              onTap: () {
                widget.onBeforeAction();
                showSettingsChoiceModal<AetherScanMode>(
                  context: context,
                  title: l10n.scanProfileTitle,
                  selectedValue: settings.aetherScanMode,
                  onSelected: notifier.setAetherScanMode,
                  asBottomSheet: widget.asBottomSheet,
                  options: [
                    for (final m in AetherScanMode.values)
                      (
                        value: m,
                        label: scanModeDisplayLabel(m, isFa),
                        description: '--scan ${m.cliValue}',
                      ),
                  ],
                );
              },
              trailing: _MinimalValueChevron(
                label: settings.aetherScanMode.cliValue,
              ),
            ),
            _divider(palette),

            // TLS Fragmentation (--fragment)
            _AntiCensorshipRow(
              icon: AzadiIconId.lockSecure,
              title: l10n.tlsFragmentTitle,
              subtitle: settings.tlsFragmentEnabled
                  ? '${settings.tlsFragmentSize} bytes • ${settings.tlsFragmentDelay} ms'
                  : l10n.tlsFragmentSubtitle,
              onTap: settings.tlsFragmentEnabled
                  ? () {
                      widget.onBeforeAction();
                      _showFragmentTuningModal(
                        context: context,
                        initialSize: settings.tlsFragmentSize,
                        initialDelay: settings.tlsFragmentDelay,
                        onSave: (s, d) {
                          notifier.setTlsFragmentSize(s);
                          notifier.setTlsFragmentDelay(d);
                        },
                      );
                    }
                  : null,
              trailing: AzadiSwitchPill(
                value: settings.tlsFragmentEnabled,
                semanticLabel: l10n.tlsFragmentTitle,
                onChanged: (v) {
                  widget.onBeforeAction();
                  notifier.setTlsFragmentEnabled(v);
                },
              ),
            ),
            _divider(palette),

            // Encrypted Client Hello (ECH)
            _AntiCensorshipRow(
              icon: AzadiIconId.shieldProtected,
              title: l10n.echTitle,
              subtitle: l10n.echSubtitle,
              trailing: AzadiSwitchPill(
                value: settings.echEnabled,
                semanticLabel: l10n.echTitle,
                onChanged: (v) {
                  widget.onBeforeAction();
                  notifier.setEchEnabled(v);
                },
              ),
            ),
            _divider(palette),

            // IP Priority (-4 / --dual / -6): inline on Desktop, bottom on compact Mobile
            _AntiCensorshipRow(
              icon: AzadiIconId.serversGlobe,
              title: l10n.ipPriorityTitle,
              subtitle: l10n.ipPrioritySubtitle,
              trailing: widget.asBottomSheet
                  ? null
                  : AzadiSegmentedControl<AetherIpPreference>(
                      height: 38,
                      expanded: false,
                      selectedValue: settings.ipPreference,
                      onSelected: (v) {
                        widget.onBeforeAction();
                        notifier.setIpPreference(v);
                      },
                      options: [
                        const (value: AetherIpPreference.v4, label: 'IPv4'),
                        (
                          value: AetherIpPreference.both,
                          label: isFa ? 'دوپشته' : 'Dual',
                        ),
                        const (value: AetherIpPreference.v6, label: 'IPv6'),
                      ],
                    ),
              bottomControl: widget.asBottomSheet
                  ? AzadiSegmentedControl<AetherIpPreference>(
                      height: 34,
                      expanded: true,
                      selectedValue: settings.ipPreference,
                      onSelected: (v) {
                        widget.onBeforeAction();
                        notifier.setIpPreference(v);
                      },
                      options: [
                        (
                          value: AetherIpPreference.v4,
                          label: isFa ? 'IPv4 (-4)' : 'IPv4 Only',
                        ),
                        (
                          value: AetherIpPreference.both,
                          label: isFa ? 'دوپشته (Dual)' : 'Dual-Stack',
                        ),
                        (
                          value: AetherIpPreference.v6,
                          label: isFa ? 'IPv6 (-6)' : 'IPv6 Only',
                        ),
                      ],
                    )
                  : null,
            ),
            _divider(palette),

            // Custom TUN MTU (1200..1500)
            _AntiCensorshipRow(
              icon: AzadiIconId.tunMode,
              title: l10n.customMtuTitle,
              subtitle: l10n.customMtuSubtitle,
              onTap: () {
                widget.onBeforeAction();
                _showTextEditModal(
                  context: context,
                  title: l10n.customMtuTitle,
                  subtitle: l10n.customMtuSubtitle,
                  initialValue: '${settings.customMtu}',
                  hint: '1280',
                  keyboardType: TextInputType.number,
                  onSave: (raw) {
                    final parsed = int.tryParse(raw.trim());
                    if (parsed != null) {
                      notifier.setCustomMtu(parsed);
                    }
                  },
                );
              },
              trailing: _MinimalValueChevron(
                label: AzadiFormatters.localizeDigits(
                  '${settings.customMtu}',
                  isFa: isFa,
                ),
              ),
            ),
            _divider(palette),

            // Upstream Chain Proxy (--upstream)
            _AntiCensorshipRow(
              icon: AzadiIconId.dnsServer,
              title: l10n.upstreamProxyTitle,
              subtitle: settings.upstreamProxyUrl.isEmpty
                  ? l10n.upstreamProxyHint
                  : settings.upstreamProxyUrl,
              onTap: () {
                widget.onBeforeAction();
                _showTextEditModal(
                  context: context,
                  title: l10n.upstreamProxyTitle,
                  subtitle: l10n.upstreamProxyHint,
                  initialValue: settings.upstreamProxyUrl,
                  hint: 'socks5://127.0.0.1:1080',
                  onSave: notifier.setUpstreamProxyUrl,
                );
              },
              trailing: _MinimalValueChevron(
                label: settings.upstreamProxyUrl.isEmpty
                    ? (isFa ? 'خاموش' : 'Off')
                    : (isFa ? 'فعال' : 'Set'),
                monospace: false,
              ),
            ),
            _divider(palette),

            // Rescan Gateway (enabled only while connected in Turbo mode)
            Opacity(
              opacity: canRescanGateway ? 1.0 : 0.50,
              child: _AntiCensorshipRow(
                icon: AzadiIconId.refreshPing,
                title: l10n.rescanGatewayTooltip,
                subtitle: canRescanGateway
                    ? (isFa
                        ? 'اسکن گیت‌وی تازه کلودفلر هنگام افت سرعت (--no-quick-reconnect)'
                        : 'Find a fresh Cloudflare gateway if speed drops (--no-quick-reconnect)')
                    : (isFa
                        ? 'فقط هنگام اتصال در حالت Turbo فعال است'
                        : 'Available only while connected in Turbo mode'),
                onTap: canRescanGateway
                    ? () {
                        widget.onBeforeAction();
                        ref
                            .read(vpnControllerProvider.notifier)
                            .rescanGateway();
                      }
                    : null,
                trailing: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: canRescanGateway
                        ? palette.activeTint
                        : palette.cardHover.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: canRescanGateway
                          ? palette.activeBorder
                          : palette.borderSubtle,
                    ),
                  ),
                  child: Text(
                    canRescanGateway
                        ? (isFa ? 'اسکن مجدد' : 'Rescan')
                        : (isFa ? 'غیرفعال' : 'Inactive'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color:
                          canRescanGateway ? palette.accent : palette.textMuted,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AntiCensorshipRow extends StatelessWidget {
  const _AntiCensorshipRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.bottomControl,
    this.onTap,
  });

  final AzadiIconId icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final Widget? bottomControl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                AzadiIcon(icon, size: 20, color: palette.textSub),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: palette.textMain,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSub,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 12),
                  trailing!,
                ],
              ],
            ),
            if (bottomControl != null) ...[
              const SizedBox(height: 10),
              bottomControl!,
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return body;
    return AzadiHoverRegion(
      onTap: onTap,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        color: hovered ? palette.softHover : palette.softHoverRest,
        child: body,
      ),
    );
  }
}

class _MonoBadge extends StatelessWidget {
  const _MonoBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: palette.activeTint,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.activeBorder),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'JetBrains Mono',
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: palette.accent,
        ),
      ),
    );
  }
}

class _MinimalValueChevron extends StatelessWidget {
  const _MinimalValueChevron({
    required this.label,
    this.monospace = true,
  });

  final String label;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: monospace ? 'JetBrains Mono' : null,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: palette.textSub,
          ),
        ),
        const SizedBox(width: 8),
        AzadiIcon(
          AzadiIconId.chevronForward,
          size: 16,
          color: palette.textSub,
        ),
      ],
    );
  }
}

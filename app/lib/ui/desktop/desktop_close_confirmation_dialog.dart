import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/constants/asset_paths.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/vpn/stage1_relays.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_state.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_ui_primitives.dart';
import '../theme/azadi_colors.dart';

enum _CloseActionChoice {
  minimizeToTray,
  quitCompletely,
}

/// Stitch-aligned Desktop Close Confirmation Modal (`448px` width, Dark & Light,
/// EN LTR & FA RTL) displayed when the user clicks window `×` while
/// [CloseButtonBehavior.askEveryTime] is active.
Future<void> showAzadiCloseConfirmationModal(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function() onMinimizeToTray,
  required Future<void> Function() onQuitCompletely,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => _AzadiCloseConfirmationDialog(
      onMinimizeToTray: onMinimizeToTray,
      onQuitCompletely: onQuitCompletely,
    ),
  );
}

class _AzadiCloseConfirmationDialog extends ConsumerStatefulWidget {
  const _AzadiCloseConfirmationDialog({
    required this.onMinimizeToTray,
    required this.onQuitCompletely,
  });

  final Future<void> Function() onMinimizeToTray;
  final Future<void> Function() onQuitCompletely;

  @override
  ConsumerState<_AzadiCloseConfirmationDialog> createState() =>
      _AzadiCloseConfirmationDialogState();
}

class _AzadiCloseConfirmationDialogState
    extends ConsumerState<_AzadiCloseConfirmationDialog> {
  _CloseActionChoice _selected = _CloseActionChoice.minimizeToTray;
  bool _rememberChoice = false;
  bool _submitting = false;

  static const String _powerSvgBody =
      '<path d="M12 3.5V11.5"/><path d="M17.2 6.4A7.5 7.5 0 1 1 6.8 6.4"/>';

  Future<void> _confirm() async {
    if (_submitting) return;
    setState(() => _submitting = true);

    if (_rememberChoice) {
      await ref.read(settingsProvider.notifier).setCloseButtonBehavior(
            _selected == _CloseActionChoice.minimizeToTray
                ? CloseButtonBehavior.minimizeToTray
                : CloseButtonBehavior.quitCompletely,
          );
    }

    if (!mounted) return;
    Navigator.of(context).pop();

    if (_selected == _CloseActionChoice.minimizeToTray) {
      await widget.onMinimizeToTray();
    } else {
      await widget.onQuitCompletely();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final l10n = AppLocalizations.of(context);
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final vpn = ref.watch(vpnControllerProvider);
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final relaysUi = ref.watch(stage1RelaysProvider);
    final groups = ref
        .read(stage1RelaysProvider.notifier)
        .buildGroups(remoteConfig: remoteConfig);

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

    final (statusLabel, statusColor) = switch (vpn.status) {
      VpnConnectionStatus.connected => (
          l10n.closeConfirmStatusProtected,
          palette.isDark
              ? AzadiColors.statusConnected
              : const Color(0xFF047857),
        ),
      VpnConnectionStatus.connecting => (
          l10n.closeConfirmStatusConnecting,
          palette.isDark
              ? AzadiColors.statusConnecting
              : const Color(0xFFB45309),
        ),
      VpnConnectionStatus.error => (
          l10n.closeConfirmStatusError,
          AzadiColors.statusError,
        ),
      VpnConnectionStatus.idle => (
          l10n.closeConfirmStatusDisconnected,
          palette.textSub,
        ),
    };

    final liveEndpointLabel = vpn.isConnected
        ? '${activeRelay.title}${vpn.activeTransport != null && vpn.activeTransport!.isNotEmpty ? ' • ${vpn.activeTransport}' : ''}'
        : activeRelay.title;

    final primaryAccent = palette.ctaBackground;
    final accentText = palette.accent;
    final shadowColor = palette.isDark
        ? const Color(0xB3020617)
        : const Color(0x29090E1C);
    final hoverOutline = palette.isDark
        ? const Color(0xFF334E82)
        : const Color(0xFFC8BAA6);

    final isQuit = _selected == _CloseActionChoice.quitCompletely;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 448),
        child: Container(
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: palette.borderStrong),
            boxShadow: [
              BoxShadow(
                color: shadowColor,
                blurRadius: 54,
                offset: const Offset(0, 24),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: palette.borderSubtle,
                    ),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SvgPicture.asset(
                      AssetPaths.iconConnected,
                      width: 40,
                      height: 40,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.closeConfirmTitle,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: palette.textMain,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: statusColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text.rich(
                                  TextSpan(
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: palette.textSub,
                                    ),
                                    children: [
                                      TextSpan(
                                          text: '${l10n.closeConfirmTunnelIs} '),
                                      TextSpan(
                                        text: statusLabel,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: statusColor,
                                        ),
                                      ),
                                      TextSpan(text: ' • $liveEndpointLabel'),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: l10n.closeConfirmKeepOpenTooltip,
                      child: AzadiHoverRegion(
                        onTap: () => Navigator.of(context).pop(),
                        borderRadius: BorderRadius.circular(8),
                        builder: (context, hovered) => AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          curve: Curves.easeOut,
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: hovered
                                ? palette.softHover
                                : palette.softHoverRest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: AzadiIcon(
                            AzadiIconId.close,
                            size: 14,
                            color: hovered ? palette.textMain : palette.textSub,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Body
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _CloseOptionCard(
                      selected: _selected == _CloseActionChoice.minimizeToTray,
                      isDanger: false,
                      title: l10n.closeConfirmTrayTitle,
                      badgeText: l10n.closeConfirmRecommendedBadge,
                      description: l10n.closeConfirmTraySubtitle,
                      accentColor: primaryAccent,
                      accentTextColor: accentText,
                      hoverOutlineColor: hoverOutline,
                      leading: AzadiIcon(
                        AzadiIconId.trayWindow,
                        size: 18,
                        color: _selected == _CloseActionChoice.minimizeToTray
                            ? accentText
                            : palette.textSub,
                      ),
                      onTap: () => setState(
                        () => _selected = _CloseActionChoice.minimizeToTray,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _CloseOptionCard(
                      selected: _selected == _CloseActionChoice.quitCompletely,
                      isDanger: true,
                      title: l10n.closeConfirmQuitTitle,
                      description: l10n.closeConfirmQuitSubtitle,
                      accentColor: AzadiColors.statusError,
                      accentTextColor: AzadiColors.statusError,
                      hoverOutlineColor: hoverOutline,
                      leading: _SvgPowerGlyph(
                        color: _selected == _CloseActionChoice.quitCompletely
                            ? AzadiColors.statusError
                            : palette.textSub,
                        svgBody: _powerSvgBody,
                      ),
                      onTap: () => setState(
                        () => _selected = _CloseActionChoice.quitCompletely,
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Remember choice checkbox row
                    AzadiHoverRegion(
                      onTap: () =>
                          setState(() => _rememberChoice = !_rememberChoice),
                      borderRadius: BorderRadius.circular(12),
                      builder: (context, hovered) => AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: palette.canvasDeep.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: hovered ? hoverOutline : palette.borderSubtle,
                          ),
                        ),
                        child: Row(
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                color: _rememberChoice
                                    ? primaryAccent
                                    : (palette.isDark
                                        ? palette.canvasDeep
                                        : palette.cardSurface),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: _rememberChoice
                                      ? primaryAccent
                                      : hoverOutline,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: _rememberChoice
                                  ? AzadiIcon(
                                      AzadiIconId.check,
                                      size: 11,
                                      color: palette.onCta,
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.closeConfirmRememberLabel,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: palette.textMain,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    l10n.closeConfirmRememberHint,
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
                      ),
                    ),
                  ],
                ),
              ),

              // Footer
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: palette.canvasDeep.withValues(alpha: 0.65),
                  border: Border(
                    top: BorderSide(color: palette.borderSubtle),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AzadiHoverRegion(
                      onTap: _submitting
                          ? null
                          : () => Navigator.of(context).pop(),
                      borderRadius: BorderRadius.circular(12),
                      builder: (context, hovered) => AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: palette.cardHover,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: hovered
                                ? primaryAccent.withValues(alpha: 0.40)
                                : palette.borderStrong,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          l10n.closeConfirmCancelButton,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: palette.textMain,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    AzadiHoverRegion(
                      onTap: _submitting ? null : _confirm,
                      borderRadius: BorderRadius.circular(12),
                      builder: (context, hovered) {
                        final normalBg = isQuit
                            ? AzadiColors.statusError
                            : palette.ctaBackground;
                        final hoverBg = isQuit
                            ? const Color(0xFFDC2626)
                            : (palette.isDark
                                ? const Color(0xFF2DD4BF)
                                : const Color(0xFF115E59));
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: hovered ? hoverBg : normalBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            isQuit
                                ? l10n.closeConfirmActionQuit
                                : l10n.closeConfirmActionMinimize,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: isQuit ? Colors.white : palette.onCta,
                            ),
                          ),
                        );
                      },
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

class _CloseOptionCard extends StatelessWidget {
  const _CloseOptionCard({
    required this.selected,
    required this.isDanger,
    required this.title,
    this.badgeText,
    required this.description,
    required this.accentColor,
    required this.accentTextColor,
    required this.hoverOutlineColor,
    required this.leading,
    required this.onTap,
  });

  final bool selected;
  final bool isDanger;
  final String title;
  final String? badgeText;
  final String description;
  final Color accentColor;
  final Color accentTextColor;
  final Color hoverOutlineColor;
  final Widget leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      builder: (context, hovered) {
        final Color bgColor;
        final Color borderColor;
        if (selected) {
          bgColor = accentColor.withValues(alpha: 0.10);
          borderColor =
              accentColor.withValues(alpha: isDanger ? 0.50 : 0.60);
        } else {
          bgColor = palette.canvasDeep.withValues(alpha: 0.60);
          borderColor = hovered ? hoverOutlineColor : palette.borderStrong;
        }

        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: selected
                      ? accentColor.withValues(alpha: 0.15)
                      : palette.cardHover,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: leading,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: palette.textMain,
                            ),
                          ),
                        ),
                        if (badgeText != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accentColor.withValues(
                                alpha: palette.isDark ? 0.20 : 0.15,
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              badgeText!,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: accentTextColor,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSub,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 2,
                    color: selected ? accentTextColor : hoverOutlineColor,
                  ),
                ),
                alignment: Alignment.center,
                child: AnimatedScale(
                  scale: selected ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 150),
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: accentTextColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SvgPowerGlyph extends StatelessWidget {
  const _SvgPowerGlyph({
    required this.color,
    required this.svgBody,
  });

  final Color color;
  final String svgBody;

  @override
  Widget build(BuildContext context) {
    final hex =
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
      'width="18" height="18" fill="none" stroke="$hex" stroke-width="1.85" '
      'stroke-linecap="round" stroke-linejoin="round">$svgBody</svg>',
      width: 18,
      height: 18,
    );
  }
}

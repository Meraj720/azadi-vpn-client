import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/constants/asset_paths.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/remote_config/update_service.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_state.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';
import '../theme/azadi_typography.dart';
import '../widgets/connect_button/azadi_connect_button.dart';
import '../widgets/debug/m2_debug_controller_bar.dart';
import '../widgets/remote/announcement_banner_card.dart';
import '../widgets/remote/update_gate_widgets.dart';
import '../widgets/vpn/vpn_disclosure_dialog.dart';

/// M1/M2 Home shell showcasing the live 4-state Squircle Connect Button,
/// Riverpod state machine, bilingual typography, announcements, and Donate CTA.
class M1HomeShell extends ConsumerStatefulWidget {
  const M1HomeShell({
    super.key,
    required this.onReplaySplash,
  });

  final VoidCallback onReplaySplash;

  @override
  ConsumerState<M1HomeShell> createState() => _M1HomeShellState();
}

class _M1HomeShellState extends ConsumerState<M1HomeShell> {
  bool _optionalUpdateDismissed = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final palette = context.azadiColors;
    final locale = settings.locale;
    final announcements = ref
        .watch(activeAnnouncementsProvider)
        .where((a) => a.displayMode == AnnouncementDisplayMode.banner)
        .toList(growable: false);
    final updateEval = ref.watch(appUpdateEvaluationProvider);
    final remoteConfig = ref.watch(remoteConfigProvider).config;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _BrandHeaderCard(
          isDark: palette.isDark,
          tagline: l10n.primaryTagline,
          statusBadge: l10n.statusBadge,
          milestoneBadge: l10n.milestoneBadge,
        ),
        const SizedBox(height: 16),
        if (!_optionalUpdateDismissed &&
            updateEval.level == UpdateGateLevel.optional)
          OptionalUpdateBannerCard(
            evaluation: updateEval,
            onDismissed: () => setState(() => _optionalUpdateDismissed = true),
          ),
        for (final ann in announcements)
          AnnouncementBannerCard(announcement: ann),
        const _SquircleConnectStageCard(),
        const SizedBox(height: 12),
        Center(
          child: OutlinedButton.icon(
            onPressed: () => launchSafeExternalHttpsUrl(
              remoteConfig.officialLinks.donate,
            ),
            icon: const AzadiIcon(
              AzadiIconId.donateHeart,
              size: 18,
              state: AzadiIconState.active,
            ),
            label: Text(l10n.donateButtonLabel),
          ),
        ),
        if (kDebugMode) ...[
          const SizedBox(height: 16),
          M2DebugControllerBar(onReplaySplash: widget.onReplaySplash),
        ],
        const SizedBox(height: 16),
        _TypographyVerificationCard(
          locale: locale,
          title: l10n.typographyCheckTitle,
          regularSample: l10n.typographyRegularSample,
          boldSample: l10n.typographyBoldSample,
          timerSample: l10n.typographyTimerSample,
        ),
        const SizedBox(height: 16),
        _IconKitPreviewCard(
          title: l10n.iconKitPreviewTitle,
          subtitle: l10n.iconKitCountSubtitle,
        ),
      ],
    );
  }
}

class _BrandHeaderCard extends StatelessWidget {
  const _BrandHeaderCard({
    required this.isDark,
    required this.tagline,
    required this.statusBadge,
    required this.milestoneBadge,
  });

  final bool isDark;
  final String tagline;
  final String statusBadge;
  final String milestoneBadge;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (isDark)
                  Flexible(
                    child: SvgPicture.asset(
                      AssetPaths.lockupHorizontalDark,
                      height: 36,
                    ),
                  )
                else ...[
                  SvgPicture.asset(
                    AssetPaths.iconConnected,
                    width: 34,
                    height: 34,
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: SvgPicture.asset(
                      AssetPaths.wordmarkLight,
                      height: 22,
                    ),
                  ),
                ],
                const SizedBox(width: 10),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.activeTint,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: palette.activeBorder),
                      ),
                      child: Text(
                        milestoneBadge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelMedium?.copyWith(
                          color: palette.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(tagline, style: textTheme.titleLarge),
            const SizedBox(height: 6),
            Row(
              children: [
                const AzadiIcon(
                  AzadiIconId.shieldProtected,
                  size: 16,
                  state: AzadiIconState.active,
                ),
                const SizedBox(width: 6),
                Text(statusBadge, style: textTheme.bodySmall),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SquircleConnectStageCard extends ConsumerWidget {
  const _SquircleConnectStageCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;
    final vpn = ref.watch(vpnControllerProvider);
    final controller = ref.read(vpnControllerProvider.notifier);
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);

    Future<void> onConnectTap() async {
      final needsDisclosure = !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          (vpn.isIdle || vpn.isError) &&
          !settings.vpnDisclosureAccepted;
      if (needsDisclosure) {
        final accepted = await showAzadiVpnDisclosureDialog(context);
        if (!accepted || !context.mounted) return;
        await settingsNotifier.setVpnDisclosureAccepted(true);
      }
      await controller.handlePrimaryTap();
    }

    final (chipText, chipColor, heading, subtitle, semanticLabel) =
        switch (vpn.status) {
      VpnConnectionStatus.idle => (
          l10n.vpnIdleChip,
          AzadiColors.textLightSub,
          l10n.vpnIdleHeading,
          l10n.vpnIdleSub,
          l10n.connectButtonConnectSemantic,
        ),
      VpnConnectionStatus.connecting => (
          vpn.isReconnecting
              ? l10n.vpnReconnectingChip
              : l10n.vpnConnectingChip,
          AzadiColors.statusConnecting,
          l10n.vpnConnectingHeading,
          vpn.connectingStage ?? l10n.vpnConnectingSub,
          l10n.connectButtonCancelSemantic,
        ),
      VpnConnectionStatus.connected => (
          l10n.vpnConnectedChip,
          AzadiColors.statusConnected,
          l10n.vpnConnectedHeading,
          vpn.activeTransport ?? 'Aether MASQUE',
          l10n.connectButtonDisconnectSemantic,
        ),
      VpnConnectionStatus.error => (
          l10n.vpnErrorChip,
          AzadiColors.statusError,
          l10n.vpnErrorHeading,
          _errorSubtitle(l10n, vpn.errorCode),
          l10n.connectButtonConnectSemantic,
        ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: chipColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: chipColor.withValues(alpha: 0.36)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: chipColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    chipText,
                    style: textTheme.labelMedium?.copyWith(
                      color: chipColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            AzadiConnectButton(
              status: vpn.status,
              transitionSeq: vpn.transitionSeq,
              semanticLabel: semanticLabel,
              onPressed: onConnectTap,
              stageSize: 270,
            ),
            const SizedBox(height: 8),
            Text(
              heading,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            if (vpn.isConnected)
              _ConnectedSessionMetricsRow(
                transportLabel: subtitle,
                latencyMs: vpn.latencyMs,
              )
            else
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: palette.textSub),
              ),
          ],
        ),
      ),
    );
  }

  static String _errorSubtitle(AppLocalizations l10n, VpnErrorCode code) {
    return switch (code) {
      VpnErrorCode.handshakeTimeout => l10n.vpnErrorHandshakeTimeout,
      VpnErrorCode.coreEngineNotConnected => l10n.vpnErrorCoreUnavailable,
      VpnErrorCode.networkUnavailable => l10n.vpnErrorNetworkUnavailable,
      VpnErrorCode.vpnPermissionDenied => l10n.vpnErrorPermissionDenied,
      VpnErrorCode.disclosureDeclined => l10n.vpnErrorDisclosureDeclined,
      VpnErrorCode.none => l10n.vpnErrorHandshakeTimeout,
    };
  }
}

class _ConnectedSessionMetricsRow extends ConsumerWidget {
  const _ConnectedSessionMetricsRow({
    required this.transportLabel,
    required this.latencyMs,
  });

  final String transportLabel;
  final int? latencyMs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elapsedSec = ref.watch(sessionElapsedSecondsProvider).value ?? 0;
    final formatted = formatSessionDuration(elapsedSec);
    final pingText = latencyMs != null ? ' • $latencyMs ms' : '';

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        '$formatted • $transportLabel$pingText',
        textAlign: TextAlign.center,
        style: AzadiTypography.tabularMetricsStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AzadiColors.statusConnected,
        ),
      ),
    );
  }
}

class _TypographyVerificationCard extends StatelessWidget {
  const _TypographyVerificationCard({
    required this.locale,
    required this.title,
    required this.regularSample,
    required this.boldSample,
    required this.timerSample,
  });

  final Locale locale;
  final String title;
  final String regularSample;
  final String boldSample;
  final String timerSample;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const AzadiIcon(
                  AzadiIconId.infoCircle,
                  size: 20,
                  state: AzadiIconState.active,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: textTheme.titleMedium)),
                Text(
                  AzadiFontLoader.hasIranYekan
                      ? 'IRANYekan (${AzadiFontLoader.loadedWeightsCount})'
                      : 'Fallback: Vazirmatn',
                  style: AzadiTypography.tabularMetricsStyle(
                    fontSize: 11,
                    color: palette.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              regularSample,
              style: AzadiTypography.styleFor(
                locale,
                fontSize: 16,
                fontWeight: FontWeight.w400,
                color: palette.textMain,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              boldSample,
              style: AzadiTypography.styleFor(
                locale,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.textMain,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: palette.canvasDeep,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.borderStrong),
              ),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  timerSample,
                  style: AzadiTypography.tabularMetricsStyle(
                    fontSize: 13,
                    color: AzadiColors.statusConnected,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconKitPreviewCard extends StatelessWidget {
  const _IconKitPreviewCard({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;
    final icons = AzadiIcons.all;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(subtitle, style: textTheme.bodySmall),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < icons.length; i++)
                  Tooltip(
                    message:
                        '${icons[i].slug}${icons[i].rtlMirror ? " (RTL)" : ""}',
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: i.isEven ? palette.canvas : palette.activeTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: i.isEven
                              ? palette.borderStrong
                              : palette.activeBorder,
                        ),
                      ),
                      child: Center(
                        child: AzadiIcon(
                          icons[i].id,
                          size: 20,
                          state: i.isEven
                              ? AzadiIconState.inactive
                              : AzadiIconState.active,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

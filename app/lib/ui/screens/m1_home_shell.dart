import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/constants/asset_paths.dart';
import '../../core/l10n/app_localizations.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';
import '../theme/azadi_typography.dart';

/// Minimal M1 structural verification view for theme tokens, brand vectors,
/// bilingual typography, and the 48-icon Pure Technical Monoline kit.
class M1HomeShell extends ConsumerWidget {
  const M1HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final palette = context.azadiColors;
    final locale = settings.locale;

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
        _ConnectionPlaceholderCard(
          connectLabel: l10n.connectLabel,
          disconnectedStatus: l10n.disconnectedStatus,
          hint: l10n.unifiedExperienceHint,
          onTapTest: () {
            ref.read(audioServiceProvider).playFireAndForget(
                  AzadiSoundEffect.tap,
                  settings: settings,
                );
          },
        ),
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
                  SvgPicture.asset(
                    AssetPaths.lockupHorizontalDark,
                    height: 36,
                  )
                else ...[
                  SvgPicture.asset(
                    AssetPaths.iconConnected,
                    width: 34,
                    height: 34,
                  ),
                  const SizedBox(width: 10),
                  SvgPicture.asset(
                    AssetPaths.wordmarkLight,
                    height: 22,
                  ),
                ],
                const Spacer(),
                Container(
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
                    style: textTheme.labelMedium?.copyWith(
                      color: palette.accent,
                      fontWeight: FontWeight.w700,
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

class _ConnectionPlaceholderCard extends StatelessWidget {
  const _ConnectionPlaceholderCard({
    required this.connectLabel,
    required this.disconnectedStatus,
    required this.hint,
    required this.onTapTest,
  });

  final String connectLabel;
  final String disconnectedStatus;
  final String hint;
  final VoidCallback onTapTest;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            SvgPicture.asset(
              AssetPaths.iconIdle,
              width: 72,
              height: 72,
            ),
            const SizedBox(height: 12),
            Text(disconnectedStatus, style: textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onTapTest,
              icon: const AzadiIcon(
                AzadiIconId.smartConnect,
                size: 20,
                state: AzadiIconState.onCta,
              ),
              label: Text(
                connectLabel,
                style: TextStyle(
                  color: palette.onCta,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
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

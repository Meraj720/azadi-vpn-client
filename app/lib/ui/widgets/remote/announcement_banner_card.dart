import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/settings/settings_provider.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/remote_config/announcement_service.dart';
import '../../../core/remote_config/remote_config_models.dart';
import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../theme/azadi_colors.dart';

class AnnouncementBannerCard extends ConsumerWidget {
  const AnnouncementBannerCard({
    super.key,
    required this.announcement,
  });

  final RemoteAnnouncement announcement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(settingsProvider).locale;
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    final accentColor = switch (announcement.severity) {
      AnnouncementSeverity.info => const Color(0xFF38BDF8),
      AnnouncementSeverity.warning => AzadiColors.statusConnecting,
      AnnouncementSeverity.critical => AzadiColors.statusError,
    };

    final titleText = announcement.title.resolve(locale);
    final bodyText = announcement.body.resolve(locale);
    final ctaText = announcement.ctaLabel.resolve(locale);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: accentColor.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AzadiIcon(
                  AzadiIconId.bell,
                  size: 20,
                  state: AzadiIconState.active,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (titleText.isNotEmpty)
                        Text(
                          titleText,
                          style: textTheme.titleSmall?.copyWith(
                            color: palette.textMain,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (bodyText.isNotEmpty) ...[
                        if (titleText.isNotEmpty) const SizedBox(height: 4),
                        Text(
                          bodyText,
                          style: textTheme.bodySmall?.copyWith(
                            color: palette.textSub,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!announcement.persistent)
                  IconButton(
                    tooltip: l10n.dismissLabel,
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      ref
                          .read(activeAnnouncementsProvider.notifier)
                          .dismiss(announcement);
                    },
                    icon: const AzadiIcon(AzadiIconId.close, size: 18),
                  ),
              ],
            ),
            if (isSafeHttpsUrl(announcement.ctaUrl)) ...[
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => launchSafeExternalHttpsUrl(announcement.ctaUrl),
                  icon: const AzadiIcon(
                    AzadiIconId.externalLink,
                    size: 16,
                    state: AzadiIconState.active,
                  ),
                  label: Text(
                    ctaText.isNotEmpty ? ctaText : l10n.learnMoreLabel,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> showRemoteAnnouncementModal({
  required BuildContext context,
  required WidgetRef ref,
  required RemoteAnnouncement announcement,
}) async {
  final l10n = AppLocalizations.of(context);
  final locale = ref.read(settingsProvider).locale;
  final titleText = announcement.title.resolve(locale);
  final bodyText = announcement.body.resolve(locale);
  final ctaText = announcement.ctaLabel.resolve(locale);
  await showDialog<void>(
    context: context,
    barrierDismissible: !announcement.persistent,
    builder: (ctx) {
      return AlertDialog(
        title: Row(
          children: [
            AzadiIcon(
              announcement.severity == AnnouncementSeverity.critical
                  ? AzadiIconId.alertTriangle
                  : AzadiIconId.bell,
              size: 22,
              state: AzadiIconState.active,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(titleText.isNotEmpty ? titleText : l10n.appTitle),
            ),
          ],
        ),
        content: SingleChildScrollView(child: Text(bodyText)),
        actions: [
          if (!announcement.persistent)
            TextButton(
              onPressed: () {
                ref
                    .read(activeAnnouncementsProvider.notifier)
                    .dismiss(announcement);
                Navigator.of(ctx).pop();
              },
              child: Text(l10n.dismissLabel),
            ),
          if (isSafeHttpsUrl(announcement.ctaUrl))
            FilledButton(
              onPressed: () {
                launchSafeExternalHttpsUrl(announcement.ctaUrl);
                if (!announcement.persistent) {
                  ref
                      .read(activeAnnouncementsProvider.notifier)
                      .dismiss(announcement);
                  Navigator.of(ctx).pop();
                }
              },
              child: Text(ctaText.isNotEmpty ? ctaText : l10n.learnMoreLabel),
            ),
        ],
      );
    },
  );
}

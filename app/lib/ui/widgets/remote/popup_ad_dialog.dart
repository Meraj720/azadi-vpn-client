import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/settings/settings_provider.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/remote_config/announcement_service.dart';
import '../../../core/remote_config/remote_config_models.dart';
import '../../../core/remote_config/telemetry_service.dart';
import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../theme/azadi_colors.dart';

/// Dismissible Stage 1 Image Popup modal (`ads.popup`).
/// Never auto-executes scripts, never blocks VPN tunnels, and fails silently
/// if sponsor media fails to load.
class ImagePopupAdDialog extends ConsumerStatefulWidget {
  const ImagePopupAdDialog({
    super.key,
    required this.ad,
  });

  final RemotePopupAd ad;

  @override
  ConsumerState<ImagePopupAdDialog> createState() => _ImagePopupAdDialogState();
}

class _ImagePopupAdDialogState extends ConsumerState<ImagePopupAdDialog> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() async {
      await ref.read(settingsRepositoryProvider).recordAdImpressionEpoch(
            widget.ad.campaignId,
            DateTime.now().toUtc().millisecondsSinceEpoch,
          );
      unawaited(
        ref.read(telemetryServiceProvider).sendAdEvent(
              campaignId: widget.ad.campaignId,
              slotType: 'popup',
              action: 'impression',
            ),
      );
    });
  }

  Future<void> _handleClick() async {
    if (!isSafeHttpsUrl(widget.ad.clickUrl)) return;
    unawaited(
      ref.read(telemetryServiceProvider).sendAdEvent(
            campaignId: widget.ad.campaignId,
            slotType: 'popup',
            action: 'click',
          ),
    );
    await launchSafeExternalHttpsUrl(widget.ad.clickUrl);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(settingsProvider).locale;
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    final title = widget.ad.title.resolve(locale);
    final body = widget.ad.body.resolve(locale);
    final cta = widget.ad.ctaLabel.resolve(locale);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: palette.activeTint,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      l10n.sponsoredBadge,
                      style: textTheme.labelSmall?.copyWith(
                        color: palette.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: l10n.dismissLabel,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const AzadiIcon(AzadiIconId.close, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.network(
                    widget.ad.imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (ctx, err, st) {
                      // Fail cleanly & silently when offline/unreachable media.
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) Navigator.of(context).pop();
                      });
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
              if (title.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(title, style: textTheme.titleMedium),
              ],
              if (body.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  body,
                  style: textTheme.bodySmall?.copyWith(color: palette.textSub),
                ),
              ],
              if (isSafeHttpsUrl(widget.ad.clickUrl)) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _handleClick,
                    child: Text(cta.isNotEmpty ? cta : l10n.learnMoreLabel),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

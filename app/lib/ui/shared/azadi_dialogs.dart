import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/remote_config/update_service.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';
import '../widgets/debug/m2_debug_controller_bar.dart';
import '../widgets/remote/announcement_banner_card.dart';

/// Opens active Admin Announcements & Update status drawer/dialog cleanly
/// when tapping the top utility Notifications Bell icon.
Future<void> showAzadiNotificationsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _AzadiNotificationsDialog(),
  );
}

class _AzadiNotificationsDialog extends ConsumerWidget {
  const _AzadiNotificationsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.azadiColors;
    final l10n = AppLocalizations.of(context);
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final announcements = ref.watch(activeAnnouncementsProvider);
    final updateEval = ref.watch(appUpdateEvaluationProvider);

    return AlertDialog(
      backgroundColor: palette.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.borderStrong),
      ),
      title: Row(
        children: [
          const AzadiIcon(
            AzadiIconId.bell,
            size: 20,
            state: AzadiIconState.active,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isFa ? 'اعلان‌ها و وضعیت نسخه' : 'Notifications & Updates',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.textMain,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (updateEval.level != UpdateGateLevel.upToDate)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.activeTint,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.activeBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.optionalUpdateTitle(
                          updateEval.platformInfo.latestVersion,
                        ),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: palette.textMain,
                        ),
                      ),
                      if (updateEval.platformInfo.releaseNotes
                          .resolve(Localizations.localeOf(context))
                          .isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          updateEval.platformInfo.releaseNotes
                              .resolve(Localizations.localeOf(context)),
                          style: TextStyle(fontSize: 12, color: palette.textSub),
                        ),
                      ],
                    ],
                  ),
                ),
              if (announcements.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: palette.canvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.borderSubtle),
                  ),
                  child: Text(
                    isFa
                        ? 'هیچ اطلاعیه فعالی وجود ندارد. پیکربندی از راه دور به‌روز است.'
                        : 'No active admin announcements. Verified remote config is healthy.',
                    style: TextStyle(fontSize: 13, color: palette.textSub),
                  ),
                )
              else
                for (final RemoteAnnouncement ann in announcements)
                  AnnouncementBannerCard(announcement: ann),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            ref.read(remoteConfigProvider.notifier).refresh();
          },
          child: Text(l10n.remoteConfigRefreshButton),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dismissLabel),
        ),
      ],
    );
  }
}

/// Floating corner badge rendered strictly when [kDebugMode] is true so release
/// builds ship 100% pure UI without shifting any Stitch layout grid.
class AzadiDebugOverlayDock extends StatefulWidget {
  const AzadiDebugOverlayDock({
    super.key,
    required this.onReplaySplash,
  });

  final VoidCallback onReplaySplash;

  @override
  State<AzadiDebugOverlayDock> createState() => _AzadiDebugOverlayDockState();
}

class _AzadiDebugOverlayDockState extends State<AzadiDebugOverlayDock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return const SizedBox.shrink();
    final palette = context.azadiColors;

    return PositionedDirectional(
      bottom: 12,
      end: 12,
      child: Material(
        color: Colors.transparent,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (_expanded)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: M2DebugControllerBar(
                    onReplaySplash: () {
                      setState(() => _expanded = false);
                      widget.onReplaySplash();
                    },
                  ),
                ),
              ),
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: BorderRadius.circular(999),
              hoverColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: palette.cardSurface.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: AzadiColors.statusConnecting.withValues(alpha: 0.5),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AzadiIcon(
                      AzadiIconId.settings,
                      size: 13,
                      color: AzadiColors.statusConnecting,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'DEBUG',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: AzadiColors.statusConnecting,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../platform/android/android_vpn_bridge.dart';
import '../../../platform/android/android_vpn_engine_adapter.dart';
import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../theme/azadi_colors.dart';
import '../remote/azadi_in_app_toast.dart';

/// Queries the live Android Quick Settings Tile status (`supported`,
/// `canRequestAdd`, and `isAdded`) for Mobile Settings and post-connect prompts.
final androidQuickSettingsTileStatusProvider =
    FutureProvider.autoDispose<AndroidQuickSettingsTileStatus>((ref) {
  return ref.watch(androidVpnBridgeProvider).getQuickSettingsTileStatus();
});

/// One-time prompt shown on Android after the user's first successful VPN
/// connection, inviting them to pin the Azadi VPN Quick Settings Tile.
Future<bool> showQuickSettingsTilePromptDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => const _QuickSettingsTilePromptDialog(),
  );
  return result ?? false;
}

/// Concise step-by-step instructions shown on Android 8–12 (API 26–32) where
/// `StatusBarManager.requestAddTileService()` is unavailable.
Future<void> showQuickSettingsTileManualGuideDialog(
  BuildContext context,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => const _QuickSettingsTileManualGuideDialog(),
  );
}

/// Shared action invoked both when the user accepts the post-first-connect
/// prompt and when they tap "Quick Settings Tile" inside Mobile Settings.
Future<AndroidQuickSettingsTileAddResult>
    requestAddQuickSettingsTileWithUiFeedback({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  final bridge = ref.read(androidVpnBridgeProvider);
  final result = await bridge.requestAddQuickSettingsTile();
  ref.invalidate(androidQuickSettingsTileStatusProvider);

  if (!context.mounted) return result;
  final l10n = AppLocalizations.of(context);

  switch (result) {
    case AndroidQuickSettingsTileAddResult.added:
      showAzadiFeedbackSnackBar(
        context,
        message: l10n.quickSettingsTileAddedSuccess,
        iconId: AzadiIconId.check,
      );
    case AndroidQuickSettingsTileAddResult.alreadyAdded:
      showAzadiFeedbackSnackBar(
        context,
        message: l10n.quickSettingsTileAlreadyAdded,
        iconId: AzadiIconId.check,
      );
    case AndroidQuickSettingsTileAddResult.manualRequired:
      await showQuickSettingsTileManualGuideDialog(context);
    case AndroidQuickSettingsTileAddResult.declined:
    case AndroidQuickSettingsTileAddResult.error:
      break;
  }
  return result;
}

class _QuickSettingsTilePromptDialog extends StatelessWidget {
  const _QuickSettingsTilePromptDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('quick_settings_tile_prompt_dialog'),
      backgroundColor: palette.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.borderStrong),
      ),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: palette.activeTint,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: palette.activeBorder),
            ),
            child: const Center(
              child: AzadiIcon(
                AzadiIconId.trayWindow,
                size: 20,
                state: AzadiIconState.active,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l10n.quickSettingsTilePromptTitle,
              style: textTheme.titleMedium,
            ),
          ),
        ],
      ),
      content: Text(
        l10n.quickSettingsTilePromptBody,
        style: textTheme.bodyMedium?.copyWith(
          color: palette.textSub,
          height: 1.6,
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      actions: [
        TextButton(
          key: const Key('quick_settings_tile_prompt_later'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            l10n.quickSettingsTilePromptLater,
            style: TextStyle(color: palette.textSub),
          ),
        ),
        FilledButton(
          key: const Key('quick_settings_tile_prompt_accept'),
          style: FilledButton.styleFrom(
            backgroundColor: palette.ctaBackground,
            foregroundColor: palette.onCta,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.quickSettingsTilePromptAccept),
        ),
      ],
    );
  }
}

class _QuickSettingsTileManualGuideDialog extends StatelessWidget {
  const _QuickSettingsTileManualGuideDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('quick_settings_tile_manual_guide_dialog'),
      backgroundColor: palette.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.borderStrong),
      ),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: palette.activeTint,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: palette.activeBorder),
            ),
            child: const Center(
              child: AzadiIcon(
                AzadiIconId.trayWindow,
                size: 20,
                state: AzadiIconState.active,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l10n.quickSettingsTileManualTitle,
              style: textTheme.titleMedium,
            ),
          ),
        ],
      ),
      content: Text(
        l10n.quickSettingsTileManualBody,
        style: textTheme.bodyMedium?.copyWith(
          color: palette.textSub,
          height: 1.6,
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      actions: [
        FilledButton(
          key: const Key('quick_settings_tile_manual_got_it'),
          style: FilledButton.styleFrom(
            backgroundColor: palette.ctaBackground,
            foregroundColor: palette.onCta,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.quickSettingsTileManualGotIt),
        ),
      ],
    );
  }
}

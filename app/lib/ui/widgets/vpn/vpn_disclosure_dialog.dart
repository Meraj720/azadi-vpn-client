import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../theme/azadi_colors.dart';

/// Prominent in-app VPN privacy & consent disclosure shown on Android prior to
/// invoking `VpnService.prepare()`, per Google Play's `VpnService` Policy.
Future<bool> showAzadiVpnDisclosureDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => const _VpnDisclosureDialog(),
  );
  return result ?? false;
}

class _VpnDisclosureDialog extends StatelessWidget {
  const _VpnDisclosureDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      backgroundColor: palette.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.borderStrong),
      ),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: palette.activeTint,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.activeBorder),
            ),
            child: const Center(
              child: AzadiIcon(
                AzadiIconId.shieldProtected,
                size: 20,
                state: AzadiIconState.active,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l10n.vpnDisclosureTitle,
              style: textTheme.titleMedium,
            ),
          ),
        ],
      ),
      content: Text(
        l10n.vpnDisclosureBody,
        style: textTheme.bodyMedium?.copyWith(
          color: palette.textSub,
          height: 1.55,
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            l10n.vpnDisclosureDecline,
            style: TextStyle(color: palette.textSub),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AzadiColors.primary500,
            foregroundColor: AzadiColors.marble50,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.vpnDisclosureAccept),
        ),
      ],
    );
  }
}

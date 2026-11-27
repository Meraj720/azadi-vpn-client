import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/vpn/vpn_controller.dart';
import '../../../core/vpn/vpn_state.dart';
import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../theme/azadi_colors.dart';
import '../../theme/azadi_typography.dart';

/// Temporary Milestone 2 verification controls rendered ONLY in `kDebugMode`
/// so release builds compile cleanly without debug state manipulation UI.
class M2DebugControllerBar extends ConsumerWidget {
  const M2DebugControllerBar({
    super.key,
    required this.onReplaySplash,
  });

  final VoidCallback onReplaySplash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kDebugMode) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;
    final status = ref.watch(vpnControllerProvider.select((s) => s.status));
    final controller = ref.read(vpnControllerProvider.notifier);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const AzadiIcon(
                  AzadiIconId.settings,
                  size: 16,
                  state: AzadiIconState.active,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.debugControlsTitle,
                    style: textTheme.titleSmall?.copyWith(color: palette.accent),
                  ),
                ),
                Text(
                  'DEBUG',
                  style: AzadiTypography.tabularMetricsStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AzadiColors.statusConnecting,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _StateButton(
                  label: l10n.debugStateIdle,
                  dotColor: AzadiColors.textMuted,
                  selected: status == VpnConnectionStatus.idle,
                  onTap: () => controller.debugSetState(VpnConnectionStatus.idle),
                ),
                _StateButton(
                  label: l10n.debugStateConnecting,
                  dotColor: AzadiColors.statusConnecting,
                  selected: status == VpnConnectionStatus.connecting,
                  onTap: () =>
                      controller.debugSetState(VpnConnectionStatus.connecting),
                ),
                _StateButton(
                  label: l10n.debugStateConnected,
                  dotColor: AzadiColors.statusConnected,
                  selected: status == VpnConnectionStatus.connected,
                  onTap: () =>
                      controller.debugSetState(VpnConnectionStatus.connected),
                ),
                _StateButton(
                  label: l10n.debugStateError,
                  dotColor: AzadiColors.statusError,
                  selected: status == VpnConnectionStatus.error,
                  onTap: () =>
                      controller.debugSetState(VpnConnectionStatus.error),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () =>
                      controller.debugRunSimulation(succeed: true),
                  child: Text(l10n.debugSimulateConnect),
                ),
                OutlinedButton(
                  onPressed: () =>
                      controller.debugRunSimulation(succeed: false),
                  child: Text(l10n.debugSimulateError),
                ),
                OutlinedButton(
                  onPressed: onReplaySplash,
                  child: Text(l10n.debugReplaySplash),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StateButton extends StatelessWidget {
  const _StateButton({
    required this.label,
    required this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: palette.activeTint,
      side: BorderSide(
        color: selected ? palette.activeBorder : palette.borderStrong,
      ),
      avatar: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
      ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? palette.accent : palette.textMain,
        ),
      ),
    );
  }
}

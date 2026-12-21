import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/vpn/vpn_controller.dart';
import '../widgets/vpn/vpn_disclosure_dialog.dart';

bool _disclosureDialogInFlight = false;

/// Shared one-tap connect/disconnect handler honoring Android's Google Play
/// prominent VPN disclosure requirement before OS `VpnService.prepare()`.
Future<void> triggerAzadiPrimaryVpnAction(
  BuildContext context,
  WidgetRef ref,
) async {
  if (_disclosureDialogInFlight) {
    return;
  }
  final controller = ref.read(vpnControllerProvider.notifier);
  final settings = ref.read(settingsProvider);
  final vpnState = ref.read(vpnControllerProvider);
  final needsDisclosure = !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      (vpnState.isIdle || vpnState.isError) &&
      !settings.vpnDisclosureAccepted;

  if (needsDisclosure) {
    _disclosureDialogInFlight = true;
    final bool accepted;
    try {
      accepted = await showAzadiVpnDisclosureDialog(context);
    } finally {
      _disclosureDialogInFlight = false;
    }
    if (!accepted) {
      controller.reportDisclosureDeclined();
      return;
    }
    await ref.read(settingsProvider.notifier).setVpnDisclosureAccepted(true);
  }

  await controller.handlePrimaryTap(fromUiTap: true);
}

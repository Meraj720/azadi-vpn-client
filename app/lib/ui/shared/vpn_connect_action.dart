import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/vpn/vpn_controller.dart';
import '../widgets/vpn/vpn_disclosure_dialog.dart';

/// Shared one-tap connect/disconnect handler honoring Android's Google Play
/// prominent VPN disclosure requirement before OS `VpnService.prepare()`.
Future<void> triggerAzadiPrimaryVpnAction(
  BuildContext context,
  WidgetRef ref,
) async {
  final settings = ref.read(settingsProvider);
  final vpnState = ref.read(vpnControllerProvider);
  final needsDisclosure = !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      (vpnState.isIdle || vpnState.isError) &&
      !settings.vpnDisclosureAccepted;

  if (needsDisclosure) {
    final accepted = await showAzadiVpnDisclosureDialog(context);
    if (!accepted) {
      ref.read(vpnControllerProvider.notifier).reportDisclosureDeclined();
      return;
    }
    await ref.read(settingsProvider.notifier).setVpnDisclosureAccepted(true);
  }

  await ref.read(vpnControllerProvider.notifier).handlePrimaryTap();
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/vpn/stage1_relays.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/vpn_routing_ui_helpers.dart';
import '../theme/azadi_colors.dart';

/// Flagship simplified Desktop Servers screen:
/// 1. **Free Plan**: `Turbo (Anti-Filter)` vs `Global (Anti-Sanction & AI)`
/// 2. **Pro Locations (Coming Soon)**: curated Stage 2 country preview
class DesktopServersScreen extends ConsumerWidget {
  const DesktopServersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final relaysUi = ref.watch(stage1RelaysProvider);
    final relaysNotifier = ref.read(stage1RelaysProvider.notifier);

    final emergencyGroups = relaysNotifier
        .buildGroups(remoteConfig: remoteConfig)
        .where((g) => g.category == Stage1RelayCategory.emergency)
        .toList(growable: false);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Toolbar: title + live Ping + optional Add Config (hidden in v1.0)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isFa ? 'سرورها و حالت اتصال' : 'Servers & Plan',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: palette.textMain,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: relaysUi.isPinging
                        ? null
                        : () => relaysNotifier.runPingTests(
                              remoteConfig: remoteConfig,
                            ),
                    icon: const AzadiIcon(
                      AzadiIconId.refreshPing,
                      size: 16,
                      state: AzadiIconState.active,
                    ),
                    label: Text(
                      relaysUi.isPinging
                          ? (isFa ? 'در حال سنجش...' : 'Testing...')
                          : (isFa ? 'تست پینگ' : 'Test Ping'),
                    ),
                  ),
                  if (remoteConfig.featureFlags.customConfigsEnabled) ...[
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () {},
                      icon: const AzadiIcon(
                        AzadiIconId.plus,
                        size: 16,
                        state: AzadiIconState.onCta,
                      ),
                      label: Text(isFa ? 'افزودن کانفیگ' : 'Add Config'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),

              // 1. Free Plan (Turbo Anti-Filter vs Global Anti-Sanction & AI)
              const AzadiFreePlanCardsSection(),
              const SizedBox(height: 16),

              // 2. Pro Locations (Coming Soon preview)
              const AzadiProLocationsCard(),

              // Optional signed Emergency Rescue Nodes (shown only if present)
              if (emergencyGroups.isNotEmpty) ...[
                const SizedBox(height: 16),
                for (final group in emergencyGroups)
                  _EmergencyGroupCard(group: group, isFa: isFa),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmergencyGroupCard extends ConsumerWidget {
  const _EmergencyGroupCard({
    required this.group,
    required this.isFa,
  });

  final Stage1RelayGroup group;
  final bool isFa;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.azadiColors;
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final relaysUi = ref.watch(stage1RelaysProvider);

    return AzadiSurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Text(
              isFa ? group.titleFa : group.titleEn,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: palette.textMain,
              ),
            ),
          ),
          Divider(height: 1, color: palette.borderSubtle),
          for (final relay in group.relays)
            InkWell(
              onTap: () => settingsNotifier.setPreferredRelayId(relay.id),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFa ? relay.titleFa : relay.titleEn,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: settings.preferredRelayId == relay.id
                                  ? palette.accent
                                  : palette.textMain,
                            ),
                          ),
                          Text(
                            isFa ? relay.subtitleFa : relay.subtitleEn,
                            style:
                                TextStyle(fontSize: 11.5, color: palette.textSub),
                          ),
                        ],
                      ),
                    ),
                    if (relaysUi.pingsMs[relay.id] != null)
                      AzadiLatencyCapsule(
                        pingMs: relaysUi.pingsMs[relay.id]!,
                        isFa: isFa,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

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

/// Flagship simplified Mobile Servers screen:
/// 1. **Free Plan**: `Turbo (Anti-Filter)` vs `Global (Anti-Sanction & AI)`
/// 2. **Pro Locations (Coming Soon)**: curated Stage 2 country preview
class MobileServersScreen extends ConsumerWidget {
  const MobileServersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final relaysUi = ref.watch(stage1RelaysProvider);
    final relaysNotifier = ref.read(stage1RelaysProvider.notifier);

    final emergencyGroups = relaysNotifier
        .buildGroups(remoteConfig: remoteConfig)
        .where((g) => g.category == Stage1RelayCategory.emergency)
        .toList(growable: false);

    return Column(
      children: [
        Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: palette.canvasDeep.withValues(alpha: 0.92),
            border: Border(
              bottom: BorderSide(
                color: palette.borderSubtle.withValues(alpha: 0.7),
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  isFa ? 'سرورها و پلن اتصال' : 'Servers',
                  style: TextStyle(
                    fontSize: 19,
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
                icon: const AzadiIcon(AzadiIconId.refreshPing, size: 15),
                label: Text(
                  relaysUi.isPinging
                      ? (isFa ? 'در حال تست...' : 'Testing...')
                      : (isFa ? 'تست پینگ' : 'Test Ping'),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            children: [
              if (remoteConfig.featureFlags.customConfigsEnabled) ...[
                Text(
                  isFa
                      ? 'پشتیبانی از کانفیگ سفارشی فعال شده است.'
                      : 'Custom config support enabled.',
                  style: TextStyle(fontSize: 12, color: palette.textSub),
                ),
                const SizedBox(height: 10),
              ],

              // 1. Free Plan (Turbo Anti-Filter vs Global Anti-Sanction & AI)
              const AzadiFreePlanCardsSection(compact: true),
              const SizedBox(height: 14),

              // 2. Pro Locations (Coming Soon preview)
              const AzadiProLocationsCard(compact: true),

              if (emergencyGroups.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final group in emergencyGroups)
                  AzadiSurfaceCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            isFa ? group.titleFa : group.titleEn,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: palette.textMain,
                            ),
                          ),
                        ),
                        Divider(height: 1, color: palette.borderSubtle),
                        for (final relay in group.relays)
                          ListTile(
                            dense: true,
                            onTap: () =>
                                settingsNotifier.setPreferredRelayId(relay.id),
                            title: Text(isFa ? relay.titleFa : relay.titleEn),
                            subtitle:
                                Text(isFa ? relay.subtitleFa : relay.subtitleEn),
                          ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

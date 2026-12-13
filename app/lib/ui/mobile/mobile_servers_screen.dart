import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/vpn/stage1_relays.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_routing_options.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/vpn_routing_ui_helpers.dart';
import '../theme/azadi_colors.dart';

/// Stitch v2 Mobile Servers screen:
/// - Header (`Servers` + dynamic summary + square Ping test icon button)
/// - Full-width search input + 4-tab filter bar (`Free` active by default)
/// - Stacked `Smart Connect`, `Turbo`, `Global`, and Pro teaser / Pro countries
class MobileServersScreen extends ConsumerStatefulWidget {
  const MobileServersScreen({super.key});

  @override
  ConsumerState<MobileServersScreen> createState() =>
      _MobileServersScreenState();
}

class _MobileServersScreenState extends ConsumerState<MobileServersScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  AzadiServersFilterTab _activeTab = AzadiServersFilterTab.free;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(vpnControllerProvider).isConnected) return;
      unawaited(
        ref.read(stage1RelaysProvider.notifier).runPingTests(
              remoteConfig: ref.read(remoteConfigProvider).config,
              force: false,
            ),
      );
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final relaysUi = ref.watch(stage1RelaysProvider);
    final relaysNotifier = ref.read(stage1RelaysProvider.notifier);
    final vpn = ref.watch(vpnControllerProvider);

    final emergencyGroups = relaysNotifier
        .buildGroups(remoteConfig: remoteConfig)
        .where((g) => g.category == Stage1RelayCategory.emergency)
        .toList(growable: false);

    final q = _searchQuery.trim().toLowerCase();
    final filteredEmergency = q.isEmpty
        ? emergencyGroups
        : emergencyGroups
            .where(
              (g) =>
                  g.titleEn.toLowerCase().contains(q) ||
                  g.titleFa.toLowerCase().contains(q) ||
                  g.relays.any(
                    (r) =>
                        r.titleEn.toLowerCase().contains(q) ||
                        r.titleFa.toLowerCase().contains(q),
                  ),
            )
            .toList(growable: false);

    final proCount = AzadiCountries.proLocations.length;
    final summaryText = switch (_activeTab) {
      AzadiServersFilterTab.free => l10n.serversFreeSummary,
      AzadiServersFilterTab.pro => l10n.serversProSummary(proCount),
      AzadiServersFilterTab.favorites => l10n.serversTabFavorites,
      AzadiServersFilterTab.all => l10n.serversAllSummary(proCount),
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Stitch Mobile Header: Title + Summary + 40x40 Refresh Ping button
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.serversHeaderTitle,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: palette.textMain,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    summaryText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.textSub,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            AzadiServersTestPingButton(
              compact: true,
              isPinging: relaysUi.isPinging || vpn.isRefreshingLatency,
              onPressed: () {
                if (vpn.isConnected) {
                  unawaited(
                    ref
                        .read(vpnControllerProvider.notifier)
                        .refreshLiveLatencyNow(),
                  );
                } else {
                  unawaited(
                    relaysNotifier.runPingTests(
                      remoteConfig: remoteConfig,
                      force: true,
                    ),
                  );
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Search input + 4-tab filter segmented bar
        AzadiServersSearchField(
          controller: _searchCtrl,
          hintText: l10n.serversSearchHint,
          onChanged: (v) => setState(() => _searchQuery = v),
        ),
        const SizedBox(height: 10),
        AzadiServersFilterTabBar(
          expanded: true,
          selectedTab: _activeTab,
          onSelected: (tab) => setState(() => _activeTab = tab),
        ),
        const SizedBox(height: 14),

        if (remoteConfig.featureFlags.customConfigsEnabled) ...[
          Text(
            isFa
                ? 'پشتیبانی از کانفیگ سفارشی فعال شده است.'
                : 'Custom config support enabled.',
            style: TextStyle(fontSize: 12, color: palette.textSub),
          ),
          const SizedBox(height: 10),
        ],

        switch (_activeTab) {
          AzadiServersFilterTab.free => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AzadiFreePlanCardsSection(
                  compact: true,
                  searchQuery: _searchQuery,
                ),
                const SizedBox(height: 12),
                AzadiProLocationsCard(
                  compact: true,
                  searchQuery: _searchQuery,
                  collapsible: true,
                  initiallyExpanded: false,
                  showEmptySearchCard: false,
                ),
                if (filteredEmergency.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final group in filteredEmergency)
                    _MobileEmergencyGroupCard(
                      group: group,
                      isFa: isFa,
                      onSelectRelay: settingsNotifier.setPreferredRelayId,
                    ),
                ],
              ],
            ),
          AzadiServersFilterTab.pro => AzadiProLocationsCard(
              compact: true,
              searchQuery: _searchQuery,
            ),
          AzadiServersFilterTab.favorites => AzadiServersFavoritesEmptyCard(
              compact: true,
              onViewFreeModes: () =>
                  setState(() => _activeTab = AzadiServersFilterTab.free),
            ),
          AzadiServersFilterTab.all => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AzadiFreePlanCardsSection(
                  compact: true,
                  showSectionHeader: true,
                  searchQuery: _searchQuery,
                  showEmptySearchCard: false,
                ),
                const SizedBox(height: 12),
                AzadiProLocationsCard(
                  compact: true,
                  searchQuery: _searchQuery,
                  showEmptySearchCard: q.isNotEmpty &&
                      !l10n.freePlanSmartTitle.toLowerCase().contains(q) &&
                      !l10n.freePlanTurboTitle.toLowerCase().contains(q) &&
                      !l10n.freePlanGlobalTitle.toLowerCase().contains(q),
                ),
                if (filteredEmergency.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final group in filteredEmergency)
                    _MobileEmergencyGroupCard(
                      group: group,
                      isFa: isFa,
                      onSelectRelay: settingsNotifier.setPreferredRelayId,
                    ),
                ],
              ],
            ),
        },
      ],
    );
  }
}

class _MobileEmergencyGroupCard extends StatelessWidget {
  const _MobileEmergencyGroupCard({
    required this.group,
    required this.isFa,
    required this.onSelectRelay,
  });

  final Stage1RelayGroup group;
  final bool isFa;
  final ValueChanged<String> onSelectRelay;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiSurfaceCard(
      borderColor: palette.borderStrong,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                AzadiIcon(
                  AzadiIconId.serversGlobe,
                  size: 16,
                  color: palette.textSub,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isFa ? group.titleFa : group.titleEn,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: palette.textMain,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: palette.borderStrong.withValues(alpha: 0.60),
          ),
          for (var i = 0; i < group.relays.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                color: palette.borderStrong.withValues(alpha: 0.40),
              ),
            AzadiHoverRegion(
              onTap: () => onSelectRelay(group.relays[i].id),
              builder: (context, hovered) => AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOut,
                color: hovered ? palette.softHover : palette.softHoverRest,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFa
                                ? group.relays[i].titleFa
                                : group.relays[i].titleEn,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: palette.textMain,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isFa
                                ? group.relays[i].subtitleFa
                                : group.relays[i].subtitleEn,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: palette.textSub,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AzadiIcon(
                      AzadiIconId.chevronForward,
                      size: 15,
                      color: palette.textSub,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

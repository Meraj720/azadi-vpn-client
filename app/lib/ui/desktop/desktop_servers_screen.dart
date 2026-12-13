import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/vpn/stage1_relays.dart';
import '../../core/vpn/vpn_controller.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/vpn_routing_ui_helpers.dart';
import '../theme/azadi_colors.dart';

/// Stitch v2 Desktop Servers screen:
/// - Filter bar (`All`, `Favorites`, `Free` default, `Pro`) + Search + `Test Ping`
/// - `Free` tab: full-width `Smart Connect`, 2-column `Turbo` & `Global`, and Pro teaser
/// - `Pro` tab: curated Stage 2 Pro country preview (`1:1` flags + Coming Soon)
class DesktopServersScreen extends ConsumerStatefulWidget {
  const DesktopServersScreen({super.key});

  @override
  ConsumerState<DesktopServersScreen> createState() =>
      _DesktopServersScreenState();
}

class _DesktopServersScreenState extends ConsumerState<DesktopServersScreen> {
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
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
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

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Stitch Controls & Actions Bar: Search + 4 Filter Tabs + Test Ping
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AzadiServersSearchField(
                          width: 248,
                          controller: _searchCtrl,
                          hintText: l10n.serversSearchHint,
                          onChanged: (v) => setState(() => _searchQuery = v),
                        ),
                        AzadiServersFilterTabBar(
                          selectedTab: _activeTab,
                          onSelected: (tab) => setState(() => _activeTab = tab),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AzadiServersTestPingButton(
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
              const SizedBox(height: 18),

              switch (_activeTab) {
                AzadiServersFilterTab.free => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AzadiFreePlanCardsSection(
                        searchQuery: _searchQuery,
                      ),
                      const SizedBox(height: 16),
                      AzadiProLocationsCard(
                        searchQuery: _searchQuery,
                        collapsible: true,
                        initiallyExpanded: false,
                        showEmptySearchCard: false,
                      ),
                      if (filteredEmergency.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        for (final group in filteredEmergency)
                          _EmergencyGroupCard(group: group, isFa: isFa),
                      ],
                    ],
                  ),
                AzadiServersFilterTab.pro => AzadiProLocationsCard(
                    searchQuery: _searchQuery,
                  ),
                AzadiServersFilterTab.favorites =>
                  AzadiServersFavoritesEmptyCard(
                    onViewFreeModes: () => setState(
                      () => _activeTab = AzadiServersFilterTab.free,
                    ),
                  ),
                AzadiServersFilterTab.all => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AzadiFreePlanCardsSection(
                        showSectionHeader: true,
                        searchQuery: _searchQuery,
                        showEmptySearchCard: false,
                      ),
                      const SizedBox(height: 16),
                      AzadiProLocationsCard(
                        searchQuery: _searchQuery,
                        showEmptySearchCard: q.isNotEmpty &&
                            !l10n.freePlanSmartTitle
                                .toLowerCase()
                                .contains(q) &&
                            !l10n.freePlanTurboTitle
                                .toLowerCase()
                                .contains(q) &&
                            !l10n.freePlanGlobalTitle
                                .toLowerCase()
                                .contains(q),
                      ),
                      if (filteredEmergency.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        for (final group in filteredEmergency)
                          _EmergencyGroupCard(group: group, isFa: isFa),
                      ],
                    ],
                  ),
              },
              const SizedBox(height: 8),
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
    final vpn = ref.watch(vpnControllerProvider);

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
            AzadiHoverRegion(
              onTap: () => settingsNotifier.setPreferredRelayId(relay.id),
              builder: (context, hovered) => AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOut,
                color: hovered ? palette.softHover : palette.softHoverRest,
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
                    if ((vpn.isConnected && settings.preferredRelayId == relay.id
                            ? (vpn.latencyMs ?? relaysUi.pingsMs[relay.id])
                            : relaysUi.pingsMs[relay.id]) !=
                        null)
                      AzadiLatencyCapsule(
                        pingMs: vpn.isConnected &&
                                settings.preferredRelayId == relay.id
                            ? (vpn.latencyMs ?? relaysUi.pingsMs[relay.id]!)
                            : relaysUi.pingsMs[relay.id]!,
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

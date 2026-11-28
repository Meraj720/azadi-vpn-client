import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/vpn/stage1_relays.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_ui_primitives.dart';
import '../theme/azadi_colors.dart';

enum _MobileServerTab { all, favorites }

/// Mobile Servers & Relays screen matching Stitch
/// `azadi_vpn_servers_mobile_*` with `Smart Connect (Auto)` and Stage 1
/// multi-core groups while keeping Custom configs strictly hidden when
/// `custom_configs_enabled == false`.
class MobileServersScreen extends ConsumerStatefulWidget {
  const MobileServersScreen({super.key});

  @override
  ConsumerState<MobileServersScreen> createState() =>
      _MobileServersScreenState();
}

class _MobileServersScreenState extends ConsumerState<MobileServersScreen> {
  final TextEditingController _searchController = TextEditingController();
  _MobileServerTab _tab = _MobileServerTab.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final relaysUi = ref.watch(stage1RelaysProvider);
    final relaysNotifier = ref.read(stage1RelaysProvider.notifier);

    final query = _searchController.text.trim().toLowerCase();
    final allGroups = relaysNotifier.buildGroups(remoteConfig: remoteConfig);
    final bestRelay = relaysNotifier.bestRelay(remoteConfig: remoteConfig);

    final filteredGroups = allGroups.map((group) {
      final matching = group.relays.where((relay) {
        if (_tab == _MobileServerTab.favorites &&
            !settings.favoriteRelayIds.contains(relay.id)) {
          return false;
        }
        if (query.isEmpty) return true;
        return relay.titleEn.toLowerCase().contains(query) ||
            relay.titleFa.contains(query) ||
            group.titleEn.toLowerCase().contains(query) ||
            group.titleFa.contains(query);
      }).toList(growable: false);

      return Stage1RelayGroup(
        id: group.id,
        titleEn: group.titleEn,
        titleFa: group.titleFa,
        countryCode: group.countryCode,
        category: group.category,
        relays: matching,
      );
    }).where((g) => g.relays.isNotEmpty).toList(growable: false);

    return Column(
      children: [
        // Sticky Mobile Header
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
                  isFa ? 'سرورها و مسیرها' : 'Servers',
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
              // Search input
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: palette.cardSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.borderSubtle),
                ),
                child: Row(
                  children: [
                    const AzadiIcon(
                      AzadiIconId.search,
                      size: 16,
                      state: AzadiIconState.inactive,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: isFa
                              ? 'جستجوی مسیر یا موتور...'
                              : 'Search relays or engines...',
                          hintStyle: TextStyle(
                            fontSize: 13.5,
                            color: palette.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // All / Favorites tabs (Custom hidden behind custom_configs_enabled == false)
              AzadiSegmentedControl<_MobileServerTab>(
                expanded: true,
                height: 36,
                selectedValue: _tab,
                onSelected: (v) => setState(() => _tab = v),
                options: [
                  (value: _MobileServerTab.all, label: isFa ? 'همه' : 'All'),
                  (
                    value: _MobileServerTab.favorites,
                    label: isFa ? 'محبوب‌ها' : 'Favorites',
                  ),
                ],
              ),
              if (remoteConfig.featureFlags.customConfigsEnabled) ...[
                const SizedBox(height: 8),
                Text(
                  isFa
                      ? 'پشتیبانی از کانفیگ سفارشی فعال شده است.'
                      : 'Custom config support enabled.',
                  style: TextStyle(fontSize: 12, color: palette.textSub),
                ),
              ],
              const SizedBox(height: 14),

              // Smart Connect Highlighted Card
              AzadiSurfaceCard(
                highlighted: settings.preferredRelayId == 'auto',
                backgroundColor: settings.preferredRelayId == 'auto'
                    ? palette.activeTint
                    : palette.cardSurface,
                onTap: () => settingsNotifier.setPreferredRelayId('auto'),
                child: Row(
                  children: [
                    const AzadiRelayEmblem(
                      countryCode: 'auto',
                      size: 40,
                      active: true,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  isFa
                                      ? 'اتصال هوشمند (خودکار)'
                                      : 'Smart Connect (Auto)',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: palette.textMain,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.ctaBackground,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  isFa ? 'بهترین' : 'BEST',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: palette.onCta,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            bestRelay == null
                                ? (isFa
                                    ? 'انتخاب خودکار زنجیره ضدسانسور'
                                    : 'Auto multi-core chain')
                                : (isFa
                                    ? 'پیشنهاد زنده: ${bestRelay.titleFa}'
                                    : 'Fastest: ${bestRelay.titleEn}'),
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
                    const SizedBox(width: 8),
                    if (bestRelay != null &&
                        relaysUi.pingsMs[bestRelay.id] != null) ...[
                      AzadiLatencyCapsule(
                        pingMs: relaysUi.pingsMs[bestRelay.id]!,
                        isFa: isFa,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (settings.preferredRelayId == 'auto')
                      const AzadiIcon(
                        AzadiIconId.check,
                        size: 18,
                        state: AzadiIconState.active,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (filteredGroups.isEmpty)
                AzadiSurfaceCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const AzadiIcon(
                        AzadiIconId.serversGlobe,
                        size: 28,
                        state: AzadiIconState.inactive,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isFa
                            ? 'مسیری با این فیلتر یافت نشد.'
                            : 'No relays match the active filter.',
                        style: TextStyle(color: palette.textSub),
                      ),
                    ],
                  ),
                )
              else
                for (final group in filteredGroups) ...[
                  _MobileRelayGroupAccordion(
                    group: group,
                    expanded: relaysUi.expandedGroupIds.contains(group.id) ||
                        query.isNotEmpty ||
                        _tab == _MobileServerTab.favorites,
                    selectedRelayId: settings.preferredRelayId,
                    favoriteIds: settings.favoriteRelayIds,
                    pingsMs: relaysUi.pingsMs,
                    isFa: isFa,
                    onToggleExpand: () =>
                        relaysNotifier.toggleGroupExpanded(group.id),
                    onSelectRelay: settingsNotifier.setPreferredRelayId,
                    onToggleFavorite: settingsNotifier.toggleFavoriteRelay,
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MobileRelayGroupAccordion extends StatelessWidget {
  const _MobileRelayGroupAccordion({
    required this.group,
    required this.expanded,
    required this.selectedRelayId,
    required this.favoriteIds,
    required this.pingsMs,
    required this.isFa,
    required this.onToggleExpand,
    required this.onSelectRelay,
    required this.onToggleFavorite,
  });

  final Stage1RelayGroup group;
  final bool expanded;
  final String selectedRelayId;
  final List<String> favoriteIds;
  final Map<String, int> pingsMs;
  final bool isFa;
  final VoidCallback onToggleExpand;
  final ValueChanged<String> onSelectRelay;
  final ValueChanged<String> onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final hasSelected = group.relays.any((r) => r.id == selectedRelayId);
    final bestGroupPing = group.relays
        .map((r) => pingsMs[r.id] ?? 90)
        .reduce((a, b) => a < b ? a : b);

    return AzadiSurfaceCard(
      padding: EdgeInsets.zero,
      highlighted: hasSelected,
      child: Column(
        children: [
          InkWell(
            onTap: onToggleExpand,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  AzadiRelayEmblem(
                    countryCode: group.countryCode,
                    size: 36,
                    active: hasSelected,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isFa ? group.titleFa : group.titleEn,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: palette.textMain,
                          ),
                        ),
                        Text(
                          isFa
                              ? '${AzadiFormatters.localizeDigits('${group.relays.length}', isFa: true)} مسیر فعال'
                              : '${group.relays.length} active routes',
                          style: TextStyle(fontSize: 11.5, color: palette.textSub),
                        ),
                      ],
                    ),
                  ),
                  AzadiLatencyCapsule(pingMs: bestGroupPing, isFa: isFa),
                  const SizedBox(width: 8),
                  AzadiIcon(
                    expanded
                        ? AzadiIconId.chevronDown
                        : AzadiIconId.chevronForward,
                    size: 16,
                    state: AzadiIconState.inactive,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 1, color: palette.borderSubtle),
            for (final relay in group.relays)
              _MobileRelayRow(
                relay: relay,
                selected: relay.id == selectedRelayId,
                favorite: favoriteIds.contains(relay.id),
                pingMs: pingsMs[relay.id] ?? 65,
                isFa: isFa,
                onSelect: () => onSelectRelay(relay.id),
                onToggleFavorite: () => onToggleFavorite(relay.id),
              ),
          ],
        ],
      ),
    );
  }
}

class _MobileRelayRow extends StatelessWidget {
  const _MobileRelayRow({
    required this.relay,
    required this.selected,
    required this.favorite,
    required this.pingMs,
    required this.isFa,
    required this.onSelect,
    required this.onToggleFavorite,
  });

  final Stage1RelayItem relay;
  final bool selected;
  final bool favorite;
  final int pingMs;
  final bool isFa;
  final VoidCallback onSelect;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return InkWell(
      onTap: onSelect,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        color: selected ? palette.activeTint : Colors.transparent,
        child: Row(
          children: [
            Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? palette.accent : palette.borderStrong,
                  width: selected ? 5 : 1.5,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isFa ? relay.titleFa : relay.titleEn,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? palette.accent : palette.textMain,
                    ),
                  ),
                  Text(
                    isFa ? relay.subtitleFa : relay.subtitleEn,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: palette.textSub),
                  ),
                ],
              ),
            ),
            AzadiLatencyCapsule(pingMs: pingMs, isFa: isFa),
            const SizedBox(width: 8),
            InkWell(
              onTap: onToggleFavorite,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: AzadiIcon(
                  AzadiIconId.starFavorite,
                  size: 16,
                  color: favorite
                      ? AzadiColors.statusConnecting
                      : palette.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

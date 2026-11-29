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

enum _ServerFilterTab { all, favorites }

/// Desktop Servers & Relays workspace matching Stitch
/// `azadi_vpn_servers_desktop_*` with Stage 1 multi-core groups and
/// `custom_configs_enabled: false` enforcement.
class DesktopServersScreen extends ConsumerStatefulWidget {
  const DesktopServersScreen({super.key});

  @override
  ConsumerState<DesktopServersScreen> createState() =>
      _DesktopServersScreenState();
}

class _DesktopServersScreenState extends ConsumerState<DesktopServersScreen> {
  final TextEditingController _searchController = TextEditingController();
  _ServerFilterTab _filter = _ServerFilterTab.all;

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
      final matchingRelays = group.relays.where((relay) {
        if (_filter == _ServerFilterTab.favorites &&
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
        relays: matchingRelays,
      );
    }).where((g) => g.relays.isNotEmpty).toList(growable: false);

    final leftGroups = <Stage1RelayGroup>[];
    final rightGroups = <Stage1RelayGroup>[];
    for (var i = 0; i < filteredGroups.length; i++) {
      if (i.isEven) {
        leftGroups.add(filteredGroups[i]);
      } else {
        rightGroups.add(filteredGroups[i]);
      }
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Search, Filter & Test Ping toolbar
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 280,
                        height: 40,
                        child: TextField(
                          controller: _searchController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: isFa
                                ? 'جستجوی موتور یا نود...'
                                : 'Search relay or network...',
                            hintStyle: TextStyle(
                              fontSize: 13.5,
                              color: palette.textMuted,
                            ),
                            prefixIcon: const Padding(
                              padding: EdgeInsets.all(10),
                              child: AzadiIcon(AzadiIconId.search, size: 16),
                            ),
                            filled: true,
                            fillColor: palette.cardSurface,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  BorderSide(color: palette.borderSubtle),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: palette.accent),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      AzadiSegmentedControl<_ServerFilterTab>(
                        height: 40,
                        filledActive: true,
                        selectedValue: _filter,
                        onSelected: (v) => setState(() => _filter = v),
                        options: [
                          (
                            value: _ServerFilterTab.all,
                            label: isFa ? 'همه' : 'All',
                          ),
                          (
                            value: _ServerFilterTab.favorites,
                            label: isFa ? 'محبوب‌ها' : 'Favorites',
                          ),
                        ],
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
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
                      // Custom Config button intentionally hidden when custom_configs_enabled == false (v1.0 rule)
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
                ],
              ),
              const SizedBox(height: 16),

              // Smart Connect Banner
              if (_filter == _ServerFilterTab.all)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: AzadiSurfaceCard(
                    highlighted: settings.preferredRelayId == 'auto',
                    onTap: () => settingsNotifier.setPreferredRelayId('auto'),
                    child: Row(
                      children: [
                        const AzadiRelayEmblem(
                          countryCode: 'auto',
                          size: 42,
                          active: true,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    isFa
                                        ? 'اتصال هوشمند (Smart Connect)'
                                        : 'Smart Connect',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: palette.textMain,
                                    ),
                                  ),
                                  if (settings.preferredRelayId == 'auto') ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: AzadiColors.statusConnected,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                bestRelay == null
                                    ? (isFa
                                        ? 'انتخاب خودکار بهترین مسیر بدون فیلتر'
                                        : 'Auto-pick lowest latency Stage 1 transport')
                                    : (isFa
                                        ? 'انتخاب خودکار سریع‌ترین مسیر (${bestRelay.titleFa})'
                                        : 'Auto-pick fastest (${bestRelay.titleEn})'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: palette.textSub,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (bestRelay != null &&
                            relaysUi.pingsMs[bestRelay.id] != null)
                          AzadiLatencyCapsule(
                            pingMs: relaysUi.pingsMs[bestRelay.id]!,
                            isFa: isFa,
                          ),
                      ],
                    ),
                  ),
                ),

              // Empty state or 2-column accordion grid
              if (filteredGroups.isEmpty)
                AzadiSurfaceCard(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      isFa
                          ? 'هیچ سروری مطابق فیلتر یافت نشد.'
                          : 'No matching Stage 1 relays found.',
                      style: TextStyle(color: palette.textSub),
                    ),
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 680) {
                      return Column(
                        children: [
                          for (final g in filteredGroups) ...[
                            _Stage1GroupCard(group: g, isFa: isFa),
                            const SizedBox(height: 12),
                          ],
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              for (final g in leftGroups) ...[
                                _Stage1GroupCard(group: g, isFa: isFa),
                                const SizedBox(height: 12),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            children: [
                              for (final g in rightGroups) ...[
                                _Stage1GroupCard(group: g, isFa: isFa),
                                const SizedBox(height: 12),
                              ],
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stage1GroupCard extends ConsumerWidget {
  const _Stage1GroupCard({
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
    final relaysNotifier = ref.read(stage1RelaysProvider.notifier);

    final isOpen = relaysUi.expandedGroupIds.contains(group.id);
    final hasActive = group.relays.any((r) => r.id == settings.preferredRelayId);
    final groupPings = group.relays
        .map((r) => relaysUi.pingsMs[r.id])
        .whereType<int>()
        .toList(growable: false);
    final bestPing =
        groupPings.isNotEmpty ? groupPings.reduce((a, b) => a < b ? a : b) : 64;

    final countText = AzadiFormatters.localizeDigits(
      '${group.relays.length}',
      isFa: isFa,
    );

    return AzadiSurfaceCard(
      padding: EdgeInsets.zero,
      highlighted: hasActive,
      child: Column(
        children: [
          AzadiHoverRegion(
            onTap: () => relaysNotifier.toggleGroupExpanded(group.id),
            builder: (context, hovered) => AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              color: hovered ? palette.cardHover : Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  AzadiRelayEmblem(
                    countryCode: group.countryCode,
                    size: 40,
                    active: hasActive,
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
                                isFa ? group.titleFa : group.titleEn,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textMain,
                                ),
                              ),
                            ),
                            if (hasActive) ...[
                              const SizedBox(width: 6),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: AzadiColors.statusConnected,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isFa ? '$countText مسیر فعال' : '$countText relay(s)',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AzadiLatencyCapsule(pingMs: bestPing, isFa: isFa),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: isOpen ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: const AzadiIcon(
                      AzadiIconId.chevronDown,
                      size: 16,
                      state: AzadiIconState.inactive,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isOpen)
            Container(
              decoration: BoxDecoration(
                color: palette.canvas.withValues(alpha: 0.65),
                border: Border(top: BorderSide(color: palette.borderSubtle)),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < group.relays.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        color: palette.borderSubtle.withValues(alpha: 0.6),
                      ),
                    _RelayRowItem(
                      relay: group.relays[i],
                      isFa: isFa,
                      selected:
                          settings.preferredRelayId == group.relays[i].id,
                      favorite:
                          settings.favoriteRelayIds.contains(group.relays[i].id),
                      pingMs: relaysUi.pingsMs[group.relays[i].id],
                      onSelect: () => settingsNotifier
                          .setPreferredRelayId(group.relays[i].id),
                      onToggleFavorite: () => settingsNotifier
                          .toggleFavoriteRelay(group.relays[i].id),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RelayRowItem extends StatelessWidget {
  const _RelayRowItem({
    required this.relay,
    required this.isFa,
    required this.selected,
    required this.favorite,
    required this.pingMs,
    required this.onSelect,
    required this.onToggleFavorite,
  });

  final Stage1RelayItem relay;
  final bool isFa;
  final bool selected;
  final bool favorite;
  final int? pingMs;
  final VoidCallback onSelect;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onSelect,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: selected
            ? palette.activeTint.withValues(alpha: 0.6)
            : (hovered
                ? palette.cardHover.withValues(alpha: 0.60)
                : Colors.transparent),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          isFa ? relay.titleFa : relay.titleEn,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: selected ? palette.accent : palette.textMain,
                          ),
                        ),
                      ),
                      if (selected) ...[
                        const SizedBox(width: 6),
                        Text(
                          isFa ? '• انتخاب‌شده' : '• Active',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AzadiColors.statusConnected,
                          ),
                        ),
                      ],
                    ],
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
            if (pingMs != null) ...[
              const SizedBox(width: 8),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  AzadiFormatters.formatPingMs(pingMs!, isFa: isFa),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AzadiFormatters.latencyColor(pingMs!, palette),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Tooltip(
              message: favorite
                  ? (isFa ? 'حذف از محبوب‌ها' : 'Remove favorite')
                  : (isFa ? 'افزودن به محبوب‌ها' : 'Add favorite'),
              child: AzadiHoverRegion(
                onTap: onToggleFavorite,
                borderRadius: BorderRadius.circular(8),
                builder: (context, starHovered) => AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: starHovered
                        ? palette.cardHover
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: AzadiIcon(
                    AzadiIconId.starFavorite,
                    size: 16,
                    color: favorite
                        ? AzadiColors.statusConnecting
                        : (starHovered
                            ? palette.textMain
                            : palette.iconDefault),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

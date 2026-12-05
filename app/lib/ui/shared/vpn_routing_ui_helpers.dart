import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/vpn/stage1_relays.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_routing_options.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';
import 'azadi_formatters.dart';
import 'azadi_ui_primitives.dart';
import 'country_flag_icon.dart';
import 'settings_components.dart';

String dpiNoiseDisplayLabel(DpiNoiseProfile profile, bool isFa) {
  return switch (profile) {
    DpiNoiseProfile.off => isFa ? 'خاموش (off)' : 'Off',
    DpiNoiseProfile.light => isFa ? 'سبک (light)' : 'Light',
    DpiNoiseProfile.firewall => isFa ? 'فایروال (firewall)' : 'Firewall (Default)',
    DpiNoiseProfile.balanced => isFa ? 'متعادل (balanced)' : 'Balanced',
    DpiNoiseProfile.gfw => 'GFW (Strict)',
    DpiNoiseProfile.aggressive => isFa ? 'تهاجمی (aggressive)' : 'Aggressive',
  };
}

String scanModeDisplayLabel(AetherScanMode mode, bool isFa) {
  return switch (mode) {
    AetherScanMode.turbo => isFa ? 'توربو (turbo • سریع)' : 'Turbo (Fastest)',
    AetherScanMode.balanced => isFa ? 'متعادل (balanced)' : 'Balanced',
    AetherScanMode.thorough => isFa ? 'عمیق (thorough)' : 'Thorough',
    AetherScanMode.verified => isFa ? 'تاییدشده (verified)' : 'Verified',
    AetherScanMode.ironclad => isFa ? 'آیرون‌کلد (ironclad)' : 'Ironclad',
  };
}

/// Clean 2-mode **Free Plan** selector (`Turbo (Anti-Filter)` vs
/// `Global (Anti-Sanction & AI)`) shared across Desktop & Mobile `Servers` views.
class AzadiFreePlanCardsSection extends ConsumerWidget {
  const AzadiFreePlanCardsSection({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    final isEmergency = settings.preferredRelayId.startsWith('emergency:');
    final isGlobal = !isEmergency && settings.isGlobalAntiSanction;
    final isTurbo = !isEmergency && !isGlobal;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10, left: 2, right: 2),
          child: Row(
            children: [
              const AzadiIcon(
                AzadiIconId.shieldProtected,
                size: 17,
                state: AzadiIconState.active,
              ),
              const SizedBox(width: 8),
              Text(
                l10n.freePlanSectionTitle,
                style: TextStyle(
                  fontSize: compact ? 14 : 15,
                  fontWeight: FontWeight.w800,
                  color: palette.textMain,
                ),
              ),
            ],
          ),
        ),
        _FreePlanOptionCard(
          compact: compact,
          selected: isTurbo,
          iconId: AzadiIconId.smartConnect,
          title: l10n.freePlanTurboTitle,
          badgeLabel: l10n.freePlanTurboBadge,
          badgeTint: AzadiColors.statusConnected,
          subtitle: l10n.freePlanTurboSubtitle,
          onTap: () {
            notifier.selectFreeTurboPlan();
            unawaited(
              ref.read(stage1RelaysProvider.notifier).runPingTests(
                    remoteConfig: ref.read(remoteConfigProvider).config,
                  ),
            );
          },
        ),
        SizedBox(height: compact ? 10 : 12),
        _FreePlanOptionCard(
          compact: compact,
          selected: isGlobal,
          iconId: AzadiIconId.serversGlobe,
          title: l10n.freePlanGlobalTitle,
          badgeLabel: l10n.freePlanGlobalBadge,
          badgeTint: palette.accent,
          subtitle: l10n.freePlanGlobalSubtitle,
          onTap: () {
            notifier.selectFreeGlobalPlan();
            unawaited(
              ref.read(stage1RelaysProvider.notifier).runPingTests(
                    remoteConfig: ref.read(remoteConfigProvider).config,
                  ),
            );
          },
        ),
      ],
    );
  }
}

class _FreePlanOptionCard extends StatelessWidget {
  const _FreePlanOptionCard({
    required this.compact,
    required this.selected,
    required this.iconId,
    required this.title,
    required this.badgeLabel,
    required this.badgeTint,
    required this.subtitle,
    required this.onTap,
  });

  final bool compact;
  final bool selected;
  final AzadiIconId iconId;
  final String title;
  final String badgeLabel;
  final Color badgeTint;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiSurfaceCard(
      highlighted: selected,
      backgroundColor: selected ? palette.activeTint : palette.cardSurface,
      padding: EdgeInsets.all(compact ? 14 : 16),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: compact ? 40 : 44,
            height: compact ? 40 : 44,
            decoration: BoxDecoration(
              color: selected
                  ? badgeTint.withValues(alpha: 0.16)
                  : palette.canvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? palette.activeBorder : palette.borderSubtle,
              ),
            ),
            child: Center(
              child: AzadiIcon(
                iconId,
                size: compact ? 20 : 22,
                color: selected ? palette.accent : palette.iconDefault,
              ),
            ),
          ),
          SizedBox(width: compact ? 12 : 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 14.5 : 15.5,
                          fontWeight: FontWeight.w800,
                          color: selected ? palette.accent : palette.textMain,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: badgeTint.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: badgeTint.withValues(alpha: 0.40),
                        ),
                      ),
                      child: Text(
                        badgeLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: badgeTint,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: compact ? 12 : 12.5,
                    height: 1.45,
                    color: palette.textSub,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? palette.ctaBackground : Colors.transparent,
                border: Border.all(
                  color: selected ? palette.ctaBackground : palette.borderStrong,
                  width: 1.6,
                ),
              ),
              child: selected
                  ? Center(
                      child: AzadiIcon(
                        AzadiIconId.check,
                        size: 13,
                        color: palette.onCta,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Phase 2 `Pro Locations (Coming Soon)` preview card. Tapping a country tile
/// surfaces a non-disruptive notice without modifying active VPN settings.
class AzadiProLocationsCard extends StatefulWidget {
  const AzadiProLocationsCard({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  State<AzadiProLocationsCard> createState() => _AzadiProLocationsCardState();
}

class _AzadiProLocationsCardState extends State<AzadiProLocationsCard> {
  String? _selectedProNotice;
  Timer? _noticeTimer;

  @override
  void dispose() {
    _noticeTimer?.cancel();
    super.dispose();
  }

  void _showProNotice(String countryName, AppLocalizations l10n) {
    _noticeTimer?.cancel();
    setState(() {
      _selectedProNotice = l10n.proComingSoonNotice(countryName);
    });
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() => _selectedProNotice = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';

    return AzadiSurfaceCard(
      padding: EdgeInsets.all(widget.compact ? 14 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AzadiIcon(
                AzadiIconId.proCrown,
                size: 18,
                state: AzadiIconState.active,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.proLocationsSectionTitle,
                  style: TextStyle(
                    fontSize: widget.compact ? 14.5 : 15,
                    fontWeight: FontWeight.w800,
                    color: palette.textMain,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.activeTint,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: palette.activeBorder),
                ),
                child: Text(
                  l10n.proComingSoonBadge,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: palette.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l10n.proLocationsSubtitle,
            style: TextStyle(
              fontSize: widget.compact ? 11.5 : 12.5,
              height: 1.45,
              color: palette.textSub,
            ),
          ),
          if (_selectedProNotice != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: palette.activeTint,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.activeBorder),
              ),
              child: Row(
                children: [
                  const AzadiIcon(
                    AzadiIconId.infoCircle,
                    size: 16,
                    state: AzadiIconState.active,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _selectedProNotice!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: palette.textMain,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 640
                  ? 4
                  : (constraints.maxWidth >= 420 ? 3 : 2);
              const spacing = 8.0;
              final tileWidth =
                  ((constraints.maxWidth - spacing * (cols - 1)) / cols)
                      .clamp(120.0, 260.0);
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final c in AzadiCountries.proLocations)
                    SizedBox(
                      width: tileWidth,
                      child: _ProLocationTile(
                        countryCode: c.code,
                        countryName: isFa ? c.nameFa : c.nameEn,
                        proBadge: l10n.proBadge,
                        onTap: () => _showProNotice(
                          isFa ? c.nameFa : c.nameEn,
                          l10n,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ProLocationTile extends StatelessWidget {
  const _ProLocationTile({
    required this.countryCode,
    required this.countryName,
    required this.proBadge,
    required this.onTap,
  });

  final String countryCode;
  final String countryName;
  final String proBadge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: hovered ? palette.cardHover : palette.canvas,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: hovered
                ? palette.accent.withValues(alpha: 0.45)
                : palette.borderSubtle,
          ),
        ),
        child: Row(
          children: [
            CountryFlagIcon(
              countryCode: countryCode,
              size: 20,
              iconColor: palette.iconDefault,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                countryName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textMain,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: palette.cardSurface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: palette.borderSubtle),
              ),
              child: Text(
                proBadge,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: palette.textSub,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectableOptionPill extends StatelessWidget {
  const _SelectableOptionPill({
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? palette.activeTint
              : (hovered ? palette.cardHover : palette.canvas),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? palette.activeBorder
                : (hovered
                    ? palette.accent.withValues(alpha: 0.45)
                    : palette.borderSubtle),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? palette.accent : palette.textMain,
          ),
        ),
      ),
    );
  }
}

/// Collapsible Advanced Anti-Censorship settings card (collapsed by default).
class AzadiAntiCensorshipSettingsCard extends ConsumerStatefulWidget {
  const AzadiAntiCensorshipSettingsCard({
    super.key,
    required this.onBeforeAction,
    this.asBottomSheet = false,
  });

  final VoidCallback onBeforeAction;
  final bool asBottomSheet;

  @override
  ConsumerState<AzadiAntiCensorshipSettingsCard> createState() =>
      _AzadiAntiCensorshipSettingsCardState();
}

class _AzadiAntiCensorshipSettingsCardState
    extends ConsumerState<AzadiAntiCensorshipSettingsCard> {
  bool _expanded = false;

  Widget _divider(AzadiPaletteExtension p) =>
      Divider(height: 1, color: p.borderSubtle.withValues(alpha: 0.65));

  Future<void> _showTextEditModal({
    required BuildContext context,
    required String title,
    required String subtitle,
    required String initialValue,
    required String hint,
    required ValueChanged<String> onSave,
    int maxLines = 1,
    TextInputType keyboardType = TextInputType.text,
  }) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: initialValue);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final palette = ctx.azadiColors;
        return AlertDialog(
          backgroundColor: palette.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: palette.borderStrong),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const AzadiIcon(AzadiIconId.close, size: 16),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12.5, color: palette.textSub),
                ),
                const SizedBox(height: 12),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: controller,
                    maxLines: maxLines,
                    minLines: maxLines > 1 ? 3 : 1,
                    keyboardType: keyboardType,
                    style: const TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 12.5,
                    ),
                    decoration: InputDecoration(
                      hintText: hint,
                      hintStyle: TextStyle(fontSize: 12, color: palette.textMuted),
                      filled: true,
                      fillColor: palette.canvas,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: palette.borderSubtle),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: palette.accent),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.closeConfirmCancelButton),
            ),
            FilledButton(
              onPressed: () {
                onSave(controller.text);
                Navigator.of(ctx).pop();
              },
              child: Text(
                Localizations.localeOf(ctx).languageCode == 'fa'
                    ? 'ذخیره'
                    : 'Save',
              ),
            ),
          ],
        );
      },
    );
    controller.dispose();
  }

  Future<void> _showFragmentTuningModal({
    required BuildContext context,
    required String initialSize,
    required String initialDelay,
    required void Function(String size, String delay) onSave,
  }) async {
    final l10n = AppLocalizations.of(context);
    final sizeCtrl = TextEditingController(text: initialSize);
    final delayCtrl = TextEditingController(text: initialDelay);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final palette = ctx.azadiColors;
        return AlertDialog(
          backgroundColor: palette.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: palette.borderStrong),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.tlsFragmentTitle,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const AzadiIcon(AzadiIconId.close, size: 16),
              ),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.tlsFragmentSizeLabel,
                        style: TextStyle(fontSize: 12, color: palette.textSub),
                      ),
                      const SizedBox(height: 6),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: sizeCtrl,
                          style: const TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 12.5,
                          ),
                          decoration: InputDecoration(
                            hintText: '8-16',
                            filled: true,
                            fillColor: palette.canvas,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  BorderSide(color: palette.borderSubtle),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: palette.accent),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.tlsFragmentDelayLabel,
                        style: TextStyle(fontSize: 12, color: palette.textSub),
                      ),
                      const SizedBox(height: 6),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: delayCtrl,
                          style: const TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 12.5,
                          ),
                          decoration: InputDecoration(
                            hintText: '2-10',
                            filled: true,
                            fillColor: palette.canvas,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  BorderSide(color: palette.borderSubtle),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: palette.accent),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.closeConfirmCancelButton),
            ),
            FilledButton(
              onPressed: () {
                onSave(sizeCtrl.text, delayCtrl.text);
                Navigator.of(ctx).pop();
              },
              child: Text(
                Localizations.localeOf(ctx).languageCode == 'fa'
                    ? 'ذخیره'
                    : 'Save',
              ),
            ),
          ],
        );
      },
    );
    sizeCtrl.dispose();
    delayCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final vpn = ref.watch(vpnControllerProvider);
    final canRescanGateway = vpn.isConnected &&
        settings.routeMode == AzadiRouteMode.autoDirect &&
        !settings.preferredRelayId.startsWith('emergency:');

    final summaryBadge =
        '${settings.aetherScanMode.cliValue} • ${settings.dpiNoise.cliValue}';

    return AzadiSurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          AzadiHoverRegion(
            onTap: () {
              widget.onBeforeAction();
              setState(() => _expanded = !_expanded);
            },
            builder: (context, hovered) => AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              color: hovered ? palette.cardHover : Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  const AzadiIcon(
                    AzadiIconId.shieldProtected,
                    size: 18,
                    state: AzadiIconState.active,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.antiCensorshipSectionTitle,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: palette.textMain,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isFa
                              ? 'نویز DPI، اسکن گیت‌وی، TLS Fragment، ECH، MTU و پروکسی'
                              : 'DPI noise, scan profile, TLS fragment, ECH, IP & MTU',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _MonoChipChevron(label: summaryBadge),
                  const SizedBox(width: 8),
                  RotatedBox(
                    quarterTurns: _expanded ? 1 : 0,
                    child: const AzadiIcon(AzadiIconId.chevronForward, size: 16),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            _divider(palette),
            // DPI Noise (--noize)
            _AntiCensorshipRow(
              icon: AzadiIconId.protocolKey,
              title: l10n.dpiNoiseTitle,
              subtitle: l10n.dpiNoiseSubtitle,
              onTap: () {
                widget.onBeforeAction();
                showSettingsChoiceModal<DpiNoiseProfile>(
                  context: context,
                  title: l10n.dpiNoiseTitle,
                  selectedValue: settings.dpiNoise,
                  onSelected: notifier.setDpiNoise,
                  asBottomSheet: widget.asBottomSheet,
                  options: [
                    for (final p in DpiNoiseProfile.values)
                      (
                        value: p,
                        label: dpiNoiseDisplayLabel(p, isFa),
                        description: '--noize ${p.cliValue}',
                      ),
                  ],
                );
              },
              trailing: _MonoChipChevron(label: settings.dpiNoise.cliValue),
            ),
            _divider(palette),

            // Scan Profile (--scan)
            _AntiCensorshipRow(
              icon: AzadiIconId.search,
              title: l10n.scanProfileTitle,
              subtitle: l10n.scanProfileSubtitle,
              onTap: () {
                widget.onBeforeAction();
                showSettingsChoiceModal<AetherScanMode>(
                  context: context,
                  title: l10n.scanProfileTitle,
                  selectedValue: settings.aetherScanMode,
                  onSelected: notifier.setAetherScanMode,
                  asBottomSheet: widget.asBottomSheet,
                  options: [
                    for (final m in AetherScanMode.values)
                      (
                        value: m,
                        label: scanModeDisplayLabel(m, isFa),
                        description: '--scan ${m.cliValue}',
                      ),
                  ],
                );
              },
              trailing: _MonoChipChevron(label: settings.aetherScanMode.cliValue),
            ),
            _divider(palette),

            // TLS Fragmentation (--fragment)
            _AntiCensorshipRow(
              icon: AzadiIconId.lockSecure,
              title: l10n.tlsFragmentTitle,
              subtitle: settings.tlsFragmentEnabled
                  ? '${settings.tlsFragmentSize} bytes • ${settings.tlsFragmentDelay} ms'
                  : l10n.tlsFragmentSubtitle,
              onTap: settings.tlsFragmentEnabled
                  ? () {
                      widget.onBeforeAction();
                      _showFragmentTuningModal(
                        context: context,
                        initialSize: settings.tlsFragmentSize,
                        initialDelay: settings.tlsFragmentDelay,
                        onSave: (s, d) {
                          notifier.setTlsFragmentSize(s);
                          notifier.setTlsFragmentDelay(d);
                        },
                      );
                    }
                  : null,
              trailing: AzadiSwitchPill(
                value: settings.tlsFragmentEnabled,
                semanticLabel: l10n.tlsFragmentTitle,
                onChanged: (v) {
                  widget.onBeforeAction();
                  notifier.setTlsFragmentEnabled(v);
                },
              ),
            ),
            _divider(palette),

            // Encrypted Client Hello (ECH)
            _AntiCensorshipRow(
              icon: AzadiIconId.shieldProtected,
              title: l10n.echTitle,
              subtitle: l10n.echSubtitle,
              trailing: AzadiSwitchPill(
                value: settings.echEnabled,
                semanticLabel: l10n.echTitle,
                onChanged: (v) {
                  widget.onBeforeAction();
                  notifier.setEchEnabled(v);
                },
              ),
            ),
            _divider(palette),

            // IP Priority (-4 / --dual / -6)
            _AntiCensorshipRow(
              icon: AzadiIconId.serversGlobe,
              title: l10n.ipPriorityTitle,
              subtitle: l10n.ipPrioritySubtitle,
              bottomControl: AzadiSegmentedControl<AetherIpPreference>(
                height: 34,
                expanded: true,
                selectedValue: settings.ipPreference,
                onSelected: (v) {
                  widget.onBeforeAction();
                  notifier.setIpPreference(v);
                },
                options: [
                  (
                    value: AetherIpPreference.v4,
                    label: isFa ? 'IPv4 (-4)' : 'IPv4 Only',
                  ),
                  (
                    value: AetherIpPreference.both,
                    label: isFa ? 'دوپشته (Dual)' : 'Dual-Stack',
                  ),
                  (
                    value: AetherIpPreference.v6,
                    label: isFa ? 'IPv6 (-6)' : 'IPv6 Only',
                  ),
                ],
              ),
            ),
            _divider(palette),

            // Custom TUN MTU (1200..1500)
            _AntiCensorshipRow(
              icon: AzadiIconId.tunMode,
              title: l10n.customMtuTitle,
              subtitle: l10n.customMtuSubtitle,
              onTap: () {
                widget.onBeforeAction();
                _showTextEditModal(
                  context: context,
                  title: l10n.customMtuTitle,
                  subtitle: l10n.customMtuSubtitle,
                  initialValue: '${settings.customMtu}',
                  hint: '1280',
                  keyboardType: TextInputType.number,
                  onSave: (raw) {
                    final parsed = int.tryParse(raw.trim());
                    if (parsed != null) {
                      notifier.setCustomMtu(parsed);
                    }
                  },
                );
              },
              trailing: _MonoChipChevron(
                label: AzadiFormatters.localizeDigits(
                  '${settings.customMtu}',
                  isFa: isFa,
                ),
              ),
              bottomControl: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final preset in const <int>[1280, 1360, 1400, 1420])
                    _SelectableOptionPill(
                      selected: settings.customMtu == preset,
                      label: AzadiFormatters.localizeDigits('$preset', isFa: isFa),
                      onTap: () {
                        widget.onBeforeAction();
                        notifier.setCustomMtu(preset);
                      },
                    ),
                ],
              ),
            ),
            _divider(palette),

            // Upstream Chain Proxy (--upstream)
            _AntiCensorshipRow(
              icon: AzadiIconId.dnsServer,
              title: l10n.upstreamProxyTitle,
              subtitle: settings.upstreamProxyUrl.isEmpty
                  ? l10n.upstreamProxyHint
                  : settings.upstreamProxyUrl,
              onTap: () {
                widget.onBeforeAction();
                _showTextEditModal(
                  context: context,
                  title: l10n.upstreamProxyTitle,
                  subtitle: l10n.upstreamProxyHint,
                  initialValue: settings.upstreamProxyUrl,
                  hint: 'socks5://127.0.0.1:1080',
                  onSave: notifier.setUpstreamProxyUrl,
                );
              },
              trailing: _MonoChipChevron(
                label: settings.upstreamProxyUrl.isEmpty
                    ? (isFa ? 'خاموش' : 'Off')
                    : (isFa ? 'فعال' : 'Set'),
              ),
            ),
            _divider(palette),

            // Rescan Gateway (enabled only while connected in Turbo mode)
            Opacity(
              opacity: canRescanGateway ? 1.0 : 0.50,
              child: _AntiCensorshipRow(
                icon: AzadiIconId.refreshPing,
                title: l10n.rescanGatewayTooltip,
                subtitle: canRescanGateway
                    ? (isFa
                        ? 'اسکن گیت‌وی تازه کلودفلر هنگام افت سرعت (--no-quick-reconnect)'
                        : 'Find a fresh Cloudflare gateway if speed drops (--no-quick-reconnect)')
                    : (isFa
                        ? 'فقط هنگام اتصال در حالت Turbo فعال است'
                        : 'Available only while connected in Turbo mode'),
                onTap: canRescanGateway
                    ? () {
                        widget.onBeforeAction();
                        ref
                            .read(vpnControllerProvider.notifier)
                            .rescanGateway();
                      }
                    : null,
                trailing: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: canRescanGateway
                        ? palette.activeTint
                        : palette.cardHover.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: canRescanGateway
                          ? palette.activeBorder
                          : palette.borderSubtle,
                    ),
                  ),
                  child: Text(
                    canRescanGateway
                        ? (isFa ? 'اسکن مجدد' : 'Rescan')
                        : (isFa ? 'غیرفعال' : 'Inactive'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color:
                          canRescanGateway ? palette.accent : palette.textMuted,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AntiCensorshipRow extends StatelessWidget {
  const _AntiCensorshipRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.bottomControl,
    this.onTap,
  });

  final AzadiIconId icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final Widget? bottomControl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AzadiIcon(icon, size: 20, state: AzadiIconState.inactive),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: palette.textMain,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: palette.textSub),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 10),
                trailing!,
              ],
            ],
          ),
          if (bottomControl != null) ...[
            const SizedBox(height: 10),
            bottomControl!,
          ],
        ],
      ),
    );
    if (onTap == null) return body;
    return AzadiHoverRegion(
      onTap: onTap,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        color: hovered
            ? palette.cardHover.withValues(alpha: 0.70)
            : Colors.transparent,
        child: body,
      ),
    );
  }
}

class _MonoChipChevron extends StatelessWidget {
  const _MonoChipChevron({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: palette.activeTint,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: palette.activeBorder),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: palette.accent,
            ),
          ),
        ),
        const SizedBox(width: 6),
        const AzadiIcon(AzadiIconId.chevronForward, size: 16),
      ],
    );
  }
}

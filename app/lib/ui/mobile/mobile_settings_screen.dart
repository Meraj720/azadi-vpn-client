import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/constants/brand_constants.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/telemetry/in_memory_log_store.dart';
import '../../platform/android/android_vpn_engine_adapter.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/settings_components.dart';
import '../shared/split_tunneling_dialog.dart';
import '../shared/vpn_routing_ui_helpers.dart';
import '../theme/azadi_colors.dart';
import '../widgets/remote/support_report_dialog.dart';

/// Mobile Settings screen matching `assets/ui-layouts/android/*/azadi_vpn_settings_mobile_*`
/// with Stitch stacked grouped cards, Bottom Sheet pickers, 3-toggle Audio modal,
/// Android OS Always-on Kill Switch shortcut, Custom DNS, Invite Friends,
/// Anonymous Diagnostics, Signed Remote Config refresh, and strict Stage 1
/// v1.0 fidelity (Split Tunneling hidden; `No-Logs • Open Source • v1.0.0`).
class MobileSettingsScreen extends ConsumerWidget {
  const MobileSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final audio = ref.read(audioServiceProvider);
    final remoteState = ref.watch(remoteConfigProvider);
    final logsState = ref.watch(inMemoryLogStoreProvider);

    void playTap() =>
        audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);

    final soundActiveCount = (settings.audioConnectionAndAlerts ? 1 : 0) +
        (settings.audioSplashChime ? 1 : 0) +
        (settings.audioTactileClicks ? 1 : 0);

    final themeValueLabel = switch (settings.themeMode) {
      ThemeMode.dark => isFa ? 'تیره' : 'Dark',
      ThemeMode.light => isFa ? 'روشن' : 'Light',
      ThemeMode.system => isFa ? 'سیستم' : 'System',
    };

    return Column(
      children: [
        // Sticky Header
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
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            l10n.navSettings,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: palette.textMain,
            ),
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            children: [
              _MobileSectionHeader(isFa ? 'عمومی' : 'General'),
              AzadiSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _MobileSettingRow(
                      icon: settings.themeMode == ThemeMode.light
                          ? AzadiIconId.themeSun
                          : AzadiIconId.themeMoon,
                      title: isFa ? 'ظاهر برنامه' : 'Appearance',
                      subtitle: isFa ? 'تم تیره / روشن' : 'Color theme mode',
                      onTap: () {
                        playTap();
                        showSettingsChoiceModal<ThemeMode>(
                          context: context,
                          title: l10n.themeModeLabel,
                          selectedValue: settings.themeMode,
                          onSelected: notifier.setThemeMode,
                          asBottomSheet: true,
                          options: [
                            (
                              value: ThemeMode.dark,
                              label: l10n.themeDark,
                              description: isFa
                                  ? 'لایه عمیق لاجوردی شب با کنتراست بالا'
                                  : 'Midnight Lapis dark surface',
                            ),
                            (
                              value: ThemeMode.light,
                              label: l10n.themeLight,
                              description: isFa
                                  ? 'سطح روشن سنگ مرمر جوشقان'
                                  : 'Joshaghan Marble crisp light theme',
                            ),
                            (
                              value: ThemeMode.system,
                              label: isFa ? 'هماهنگ با سیستم' : 'Follow System',
                              description: isFa
                                  ? 'مطابق تنظیمات تم اندروید'
                                  : 'Match device display appearance',
                            ),
                          ],
                        );
                      },
                      trailing: _ValueChevron(label: themeValueLabel),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.language,
                      title: isFa ? 'زبان برنامه' : 'Language',
                      subtitle: isFa ? 'جهت و فونت رابط' : 'App locale & RTL/LTR',
                      onTap: () {
                        playTap();
                        showSettingsChoiceModal<String>(
                          context: context,
                          title: l10n.languageLabel,
                          selectedValue: settings.localeCode,
                          onSelected: notifier.setLocaleCode,
                          asBottomSheet: true,
                          options: [
                            (
                              value: 'en',
                              label: l10n.languageEnglish,
                              description: 'Left-to-right English interface',
                            ),
                            (
                              value: 'fa',
                              label: l10n.languagePersian,
                              description: 'رابط کاربری فارسی راست‌به‌چپ',
                            ),
                            (
                              value: 'system',
                              label: l10n.languageSystem,
                              description: isFa
                                  ? 'تشخیص خودکار بر اساس زبان دستگاه (فارسی/انگلیسی)'
                                  : 'Follow OS language (Persian RTL or English LTR)',
                            ),
                          ],
                        );
                      },
                      trailing: _ValueChevron(
                        label: settings.localeCode == 'system'
                            ? l10n.languageSystem
                            : (isFa ? 'فارسی' : 'English'),
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.bell,
                      title: isFa ? 'جلوه‌های صوتی' : 'Sound Effects',
                      subtitle: isFa
                          ? '۳ کنترل مجزا (اتصال، شروع، لمس)'
                          : 'Alerts, startup chime & tactile clicks',
                      onTap: () {
                        playTap();
                        showSoundEffectsModal(
                          context: context,
                          asBottomSheet: true,
                        );
                      },
                      trailing: _ValueChevron(
                        label: AzadiFormatters.localizeDigits(
                          '$soundActiveCount/3',
                          isFa: isFa,
                        ),
                        accentValue: true,
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.homePortal,
                      title: l10n.skipSplashTitle,
                      subtitle: l10n.skipSplashSubtitle,
                      trailing: AzadiSwitchPill(
                        value: settings.skipSplashScreen,
                        semanticLabel: l10n.skipSplashTitle,
                        onChanged: (v) {
                          notifier.setSkipSplashScreen(v);
                          playTap();
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              _MobileSectionHeader(isFa ? 'اتصال و حفاظت' : 'Connection'),
              AzadiSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _MobileSettingRow(
                      icon: AzadiIconId.shieldProtected,
                      title: l10n.androidKillSwitchTitle,
                      subtitle: l10n.androidKillSwitchSubtitle,
                      onTap: () {
                        playTap();
                        ref
                            .read(androidVpnBridgeProvider)
                            .openAndroidVpnSettings();
                      },
                      trailing: const AzadiIcon(
                        AzadiIconId.externalLink,
                        size: 16,
                        state: AzadiIconState.inactive,
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.autoConnect,
                      title: l10n.autoConnectTitle,
                      subtitle: l10n.autoConnectSubtitle,
                      trailing: AzadiSwitchPill(
                        value: settings.autoConnectOnLaunch,
                        semanticLabel: l10n.autoConnectTitle,
                        onChanged: (v) {
                          notifier.setAutoConnectOnLaunch(v);
                          playTap();
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              _MobileSectionHeader(isFa ? 'شبکه' : 'Network'),
              AzadiSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _MobileSettingRow(
                      icon: AzadiIconId.smartRoute,
                      title: l10n.smartRouteTitle,
                      subtitle: l10n.smartRouteSubtitle,
                      trailing: AzadiSwitchPill(
                        value: settings.smartRouteEnabled,
                        semanticLabel: l10n.smartRouteTitle,
                        onChanged: (v) {
                          notifier.setSmartRouteEnabled(v);
                          playTap();
                        },
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.splitTunnel,
                      title: l10n.splitTunnelingTitle,
                      subtitle: l10n.splitTunnelingSubtitle,
                      onTap: () {
                        playTap();
                        showSplitTunnelingDialog(context, asBottomSheet: true);
                      },
                      trailing: _ValueChevron(
                        label: splitTunnelingSummaryLabel(
                          settings,
                          l10n,
                          isFa: isFa,
                        ),
                        accentValue: settings.splitTunnelingEnabled,
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.dnsServer,
                      title: isFa ? 'DNS رمزنگاری‌شده' : 'Custom DNS',
                      subtitle: isFa
                          ? 'تفکیک‌گر رمزنگاری‌شده داخل تونل'
                          : 'Encrypted DoH / DoT resolver',
                      onTap: () {
                        playTap();
                        showSettingsChoiceModal<String>(
                          context: context,
                          title: isFa ? 'انتخاب DNS امن' : 'Custom DNS',
                          selectedValue: settings.customDnsServer,
                          onSelected: notifier.setCustomDnsServer,
                          asBottomSheet: true,
                          options: customDnsOptions(isFa),
                        );
                      },
                      trailing: _ValueChevron(
                        label: settings.customDnsServer,
                        monospace: true,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AzadiAntiCensorshipSettingsCard(
                onBeforeAction: playTap,
                asBottomSheet: true,
              ),
              const SizedBox(height: 18),

              _MobileSectionHeader(
                isFa ? 'حریم خصوصی و بروزرسانی' : 'Privacy & Updates',
              ),
              AzadiSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _MobileSettingRow(
                      icon: AzadiIconId.infoCircle,
                      title: isFa ? 'گزارش‌های اتصال' : 'Connection Logs',
                      subtitle: isFa
                          ? 'مشاهده و کپی خطاهای هسته (بدون ثبت IP)'
                          : 'View & copy scrubbed core logs',
                      onTap: () {
                        playTap();
                        _showMobileConnectionLogsSheet(
                          context,
                          isFa: isFa,
                        );
                      },
                      trailing: _ValueChevron(
                        label: AzadiFormatters.localizeDigits(
                          '${logsState.entries.length}',
                          isFa: isFa,
                        ),
                        monospace: true,
                        accentValue: logsState.errorCount > 0,
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.supportChat,
                      title: l10n.reportIssueTitle,
                      subtitle: l10n.reportIssueSubtitle,
                      onTap: () {
                        playTap();
                        showSupportReportDialog(context);
                      },
                      trailing: _ValueChevron(
                        label: isFa ? 'ارسال' : 'Report',
                        accentValue: true,
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.shareReferral,
                      title: isFa ? 'دعوت از دوستان' : 'Invite Friends',
                      subtitle: isFa
                          ? 'اشتراک‌گذاری لینک رسمی Azadi VPN'
                          : 'Share official Azadi VPN download links',
                      onTap: () {
                        playTap();
                        showInviteFriendsModal(
                          context,
                          websiteUrl: remoteState.config.officialLinks.website,
                          isFa: isFa,
                        );
                      },
                      trailing: _ValueChevron(
                        label: isFa ? 'اشتراک' : 'Share',
                        accentValue: true,
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.lockSecure,
                      title: l10n.anonymousDiagnosticsTitle,
                      subtitle: l10n.anonymousDiagnosticsSubtitle,
                      trailing: AzadiSwitchPill(
                        value: settings.anonymousDiagnosticsEnabled,
                        semanticLabel: l10n.anonymousDiagnosticsTitle,
                        onChanged: (v) {
                          notifier.setAnonymousDiagnosticsEnabled(v);
                          playTap();
                        },
                      ),
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.refreshPing,
                      title: l10n.remoteConfigStatusTitle,
                      subtitle:
                          formatRemoteSourceLabel(remoteState.source, l10n),
                      trailing: OutlinedButton(
                        onPressed: remoteState.isFetching
                            ? null
                            : () {
                                playTap();
                                ref.read(remoteConfigProvider.notifier).refresh();
                              },
                        child: Text(l10n.remoteConfigRefreshButton),
                      ),
                    ),
                    _rowDivider(palette),
                    AzadiCheckUpdatesRow(
                      onBeforeAction: playTap,
                      compact: true,
                    ),
                    _rowDivider(palette),
                    _MobileSettingRow(
                      icon: AzadiIconId.serversGlobe,
                      title: isFa ? 'مخزن کدباز AGPL-3.0' : 'Open-Source GitHub',
                      subtitle: 'github.com/Meraj720/azadi-vpn-client',
                      onTap: () {
                        playTap();
                        launchSafeExternalHttpsUrl(
                          EndpointConstants.officialGithubUrl,
                        );
                      },
                      trailing: const AzadiIcon(
                        AzadiIconId.externalLink,
                        size: 16,
                        state: AzadiIconState.inactive,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Official Stage 1 Footer Pill (never v1.4.2 / No-Logs Audited)
              Center(
                child: Column(
                  children: [
                    Text(
                      '${l10n.statusBadge} • ${BrandConstants.licenseName}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.textSub,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        'Azadi VPN v${BrandConstants.appVersion}',
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 11.5,
                          color: palette.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _rowDivider(AzadiPaletteExtension p) => Divider(
        height: 1,
        thickness: 1,
        color: p.borderStrong.withValues(alpha: 0.60),
      );
}

Future<void> _showMobileConnectionLogsSheet(
  BuildContext context, {
  required bool isFa,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.azadiColors.cardSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _MobileConnectionLogsSheet(isFa: isFa),
  );
}

class _MobileConnectionLogsSheet extends ConsumerStatefulWidget {
  const _MobileConnectionLogsSheet({required this.isFa});

  final bool isFa;

  @override
  ConsumerState<_MobileConnectionLogsSheet> createState() =>
      _MobileConnectionLogsSheetState();
}

class _MobileConnectionLogsSheetState
    extends ConsumerState<_MobileConnectionLogsSheet> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final logsState = ref.watch(inMemoryLogStoreProvider);
    final entries = logsState.entries.reversed.toList(growable: false);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.isFa ? 'گزارش‌های اتصال' : 'Connection Logs',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: palette.textMain,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.isFa
                              ? 'فقط درون‌حافظه • بدون ذخیره روی دیسک • Zero-Logs'
                              : 'Memory-only • No disk logs • Scrubbed',
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AzadiSecondaryActionButton(
                    label: _copied
                        ? (widget.isFa ? 'کپی شد' : 'Copied!')
                        : (widget.isFa ? 'کپی لاگ‌ها' : 'Copy Logs'),
                    onPressed: entries.isEmpty
                        ? null
                        : () async {
                            final text = ref
                                .read(inMemoryLogStoreProvider.notifier)
                                .formatEntriesForClipboard(logsState.entries);
                            await Clipboard.setData(ClipboardData(text: text));
                            if (!mounted) return;
                            setState(() => _copied = true);
                            Future<void>.delayed(
                              const Duration(seconds: 2),
                              () {
                                if (mounted) {
                                  setState(() => _copied = false);
                                }
                              },
                            );
                          },
                  ),
                  const SizedBox(width: 8),
                  AzadiHoverRegion(
                    onTap: () =>
                        ref.read(inMemoryLogStoreProvider.notifier).clear(),
                    borderRadius: BorderRadius.circular(8),
                    builder: (context, hovered) => Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: hovered
                            ? palette.softHover
                            : palette.cardHover,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: palette.borderStrong),
                      ),
                      alignment: Alignment.center,
                      child: AzadiIcon(
                        AzadiIconId.trash,
                        size: 15,
                        color: palette.textSub,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AzadiHoverRegion(
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(8),
                    builder: (context, hovered) => Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: hovered
                            ? palette.softHover
                            : palette.softHoverRest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: AzadiIcon(
                        AzadiIconId.close,
                        size: 15,
                        color: palette.textSub,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: palette.borderStrong.withValues(alpha: 0.7),
            ),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Text(
                        widget.isFa
                            ? 'لاگی ثبت نشده است.'
                            : 'No connection logs yet.',
                        style: TextStyle(fontSize: 13, color: palette.textSub),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(14),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final levelColor = switch (entry.level) {
                          AzadiLogLevel.error => AzadiColors.statusError,
                          AzadiLogLevel.warn => AzadiColors.statusConnecting,
                          AzadiLogLevel.ok => AzadiColors.statusConnected,
                          AzadiLogLevel.info => palette.accent,
                          AzadiLogLevel.debug => palette.textSub,
                        };
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: palette.canvasDeep,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: palette.borderSubtle.withValues(alpha: 0.7),
                            ),
                          ),
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      entry.formattedTime,
                                      style: TextStyle(
                                        fontFamily: 'JetBrains Mono',
                                        fontSize: 10.5,
                                        color: palette.textMuted,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      entry.levelBadge,
                                      style: TextStyle(
                                        fontFamily: 'JetBrains Mono',
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: levelColor,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      entry.module,
                                      style: TextStyle(
                                        fontFamily: 'JetBrains Mono',
                                        fontSize: 10.5,
                                        color: palette.textSub,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                SelectableText(
                                  entry.message,
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 11.5,
                                    height: 1.35,
                                    color: palette.textMain,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileSectionHeader extends StatelessWidget {
  const _MobileSectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
          color: palette.textMuted,
        ),
      ),
    );
  }
}

class _MobileSettingRow extends StatelessWidget {
  const _MobileSettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.onTap,
  });

  final AzadiIconId icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          AzadiIcon(icon, size: 19, state: AzadiIconState.inactive),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.5, color: palette.textSub),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    );
    if (onTap == null) return row;
    return AzadiHoverRegion(
      onTap: onTap,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        color: hovered ? palette.softHover : palette.softHoverRest,
        child: row,
      ),
    );
  }
}

class _ValueChevron extends StatelessWidget {
  const _ValueChevron({
    required this.label,
    this.accentValue = false,
    this.monospace = false,
  });

  final String label;
  final bool accentValue;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 150),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: monospace ? 'JetBrains Mono' : null,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: accentValue ? palette.accent : palette.textSub,
            ),
          ),
        ),
        const SizedBox(width: 4),
        const AzadiIcon(
          AzadiIconId.chevronForward,
          size: 15,
          state: AzadiIconState.inactive,
        ),
      ],
    );
  }
}

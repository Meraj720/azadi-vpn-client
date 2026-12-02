import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/constants/brand_constants.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/settings_components.dart';
import '../theme/azadi_colors.dart';

/// Desktop Settings screen matching `assets/ui-layouts/windows/*/azadi_vpn_settings_desktop_*`
/// in a clean 2-column layout with Stage 1 v1.0 alignments (Split Tunneling
/// hidden, 3 audio toggles, Anonymous Diagnostics, Windows Service & Splash).
class DesktopSettingsScreen extends ConsumerWidget {
  const DesktopSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final audio = ref.read(audioServiceProvider);
    final remoteState = ref.watch(remoteConfigProvider);

    void playTap() =>
        audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);

    final soundActiveCount = (settings.audioConnectionAndAlerts ? 1 : 0) +
        (settings.audioSplashChime ? 1 : 0) +
        (settings.audioTactileClicks ? 1 : 0);

    final colStart = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeading(isFa ? 'عمومی' : 'General'),
        AzadiSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              // Appearance (Dark / Light / System)
              _DesktopSettingRow(
                icon: settings.themeMode == ThemeMode.light
                    ? AzadiIconId.themeSun
                    : AzadiIconId.themeMoon,
                title: isFa ? 'ظاهر برنامه' : 'Appearance',
                subtitle: isFa ? 'تم و حالت نمایش' : 'Theme & color mode',
                bottomControl: AzadiSegmentedControl<ThemeMode>(
                  height: 34,
                  expanded: true,
                  selectedValue: settings.themeMode,
                  onSelected: (m) {
                    playTap();
                    notifier.setThemeMode(m);
                  },
                  options: [
                    (value: ThemeMode.dark, label: isFa ? 'تیره' : 'Dark'),
                    (value: ThemeMode.light, label: isFa ? 'روشن' : 'Light'),
                    (value: ThemeMode.system, label: isFa ? 'سیستم' : 'System'),
                  ],
                ),
              ),
              _rowDivider(palette),

              // Language (English / فارسی)
              _DesktopSettingRow(
                icon: AzadiIconId.language,
                title: isFa ? 'زبان برنامه' : 'Language',
                subtitle: isFa ? 'جهت و زبان رابط' : 'Interface direction & locale',
                bottomControl: AzadiSegmentedControl<String>(
                  height: 34,
                  expanded: true,
                  selectedValue: settings.localeCode,
                  onSelected: (code) {
                    playTap();
                    notifier.setLocaleCode(code);
                  },
                  options: const [
                    (value: 'en', label: 'English'),
                    (value: 'fa', label: 'فارسی'),
                  ],
                ),
              ),
              _rowDivider(palette),

              // Sound Effects (opens 3-toggle & 6-sound modal)
              _DesktopSettingRow(
                icon: AzadiIconId.bell,
                title: isFa ? 'جلوه‌های صوتی' : 'Sound Effects',
                subtitle: isFa
                    ? '۳ کنترل مجزا (اتصال، شروع، لمس)'
                    : '3 toggles: alerts, splash & clicks',
                onTap: () {
                  playTap();
                  showSoundEffectsModal(context: context);
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AzadiFormatters.localizeDigits(
                        '$soundActiveCount/3',
                        isFa: isFa,
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const AzadiIcon(AzadiIconId.chevronForward, size: 16),
                  ],
                ),
              ),
              _rowDivider(palette),

              // Launch on Startup + Startup Mode (Silent in System Tray / Open Window)
              _DesktopSettingRow(
                icon: AzadiIconId.autoConnect,
                title: l10n.launchOnStartupTitle,
                subtitle: settings.launchOnStartup &&
                        settings.windowsStartupMode ==
                            WindowsStartupMode.openWindow
                    ? l10n.launchOnStartupOpenWindowSubtitle
                    : l10n.launchOnStartupSubtitle,
                trailing: AzadiSwitchPill(
                  value: settings.launchOnStartup,
                  semanticLabel: l10n.launchOnStartupTitle,
                  onChanged: (v) {
                    notifier.setLaunchOnStartup(v);
                    playTap();
                  },
                ),
                bottomControl: settings.launchOnStartup
                    ? AzadiSegmentedControl<WindowsStartupMode>(
                        height: 34,
                        expanded: true,
                        selectedValue: settings.windowsStartupMode,
                        onSelected: (mode) {
                          playTap();
                          notifier.setWindowsStartupMode(mode);
                        },
                        options: [
                          (
                            value: WindowsStartupMode.silentInTray,
                            label: l10n.launchOnStartupSilentInTray,
                          ),
                          (
                            value: WindowsStartupMode.openWindow,
                            label: l10n.launchOnStartupOpenWindow,
                          ),
                        ],
                      )
                    : null,
              ),
              _rowDivider(palette),

              // Skip Splash Screen
              _DesktopSettingRow(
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
              _rowDivider(palette),

              // Windows Splash Style
              _DesktopSettingRow(
                icon: AzadiIconId.trayWindow,
                title: l10n.windowsSplashModeTitle,
                subtitle: settings.windowsSplashMode ==
                        WindowsSplashMode.floatingCard
                    ? l10n.windowsSplashFloatingCard
                    : l10n.windowsSplashInWindow,
                onTap: () {
                  playTap();
                  showSettingsChoiceModal<WindowsSplashMode>(
                    context: context,
                    title: l10n.windowsSplashModeTitle,
                    selectedValue: settings.windowsSplashMode,
                    onSelected: notifier.setWindowsSplashMode,
                    options: [
                      (
                        value: WindowsSplashMode.inWindowSeamless,
                        label: l10n.windowsSplashInWindow,
                        description: isFa
                            ? 'نمایش یکپارچه داخل پنجره اصلی'
                            : 'Seamless boot inside main desktop window',
                      ),
                      (
                        value: WindowsSplashMode.floatingCard,
                        label: l10n.windowsSplashFloatingCard,
                        description: isFa
                            ? 'کارت فشرده مرکزی و بازشدن نرم به پنجره اصلی'
                            : 'Compact 460×312 card expanding to main window',
                      ),
                    ],
                  );
                },
                trailing: const AzadiIcon(AzadiIconId.chevronForward, size: 16),
              ),
              _rowDivider(palette),

              // Close Button Behavior (Ask every time / Minimize to Tray / Quit completely)
              _DesktopSettingRow(
                icon: AzadiIconId.close,
                title: l10n.closeButtonBehaviorTitle,
                subtitle: switch (settings.closeButtonBehavior) {
                  CloseButtonBehavior.askEveryTime =>
                    l10n.closeBehaviorAskEveryTime,
                  CloseButtonBehavior.minimizeToTray =>
                    l10n.closeBehaviorMinimizeToTray,
                  CloseButtonBehavior.quitCompletely =>
                    l10n.closeBehaviorQuitCompletely,
                },
                onTap: () {
                  playTap();
                  showSettingsChoiceModal<CloseButtonBehavior>(
                    context: context,
                    title: l10n.closeButtonBehaviorTitle,
                    selectedValue: settings.closeButtonBehavior,
                    onSelected: notifier.setCloseButtonBehavior,
                    options: [
                      (
                        value: CloseButtonBehavior.askEveryTime,
                        label: l10n.closeBehaviorAskEveryTime,
                        description: l10n.closeButtonBehaviorSubtitle,
                      ),
                      (
                        value: CloseButtonBehavior.minimizeToTray,
                        label: l10n.closeBehaviorMinimizeToTray,
                        description: l10n.closeConfirmTraySubtitle,
                      ),
                      (
                        value: CloseButtonBehavior.quitCompletely,
                        label: l10n.closeBehaviorQuitCompletely,
                        description: l10n.closeConfirmQuitSubtitle,
                      ),
                    ],
                  );
                },
                trailing: const AzadiIcon(AzadiIconId.chevronForward, size: 16),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        _SectionHeading(isFa ? 'اتصال' : 'Connection'),
        AzadiSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              // Preferred Stage 1 Protocol / Engine
              _DesktopSettingRow(
                icon: AzadiIconId.protocolKey,
                title: isFa ? 'موتور / پروتکل ترجیحی' : 'Preferred Transport',
                subtitle: isFa
                    ? 'اولویت زنجیره خودکار مرحله ۱'
                    : 'Stage 1 fallback priority lead',
                onTap: () {
                  playTap();
                  showSettingsChoiceModal<String>(
                    context: context,
                    title: isFa ? 'انتخاب موتور اتصال' : 'Preferred Transport',
                    selectedValue: settings.preferredRelayId,
                    onSelected: notifier.setPreferredRelayId,
                    options: stage1ProtocolOptions(isFa),
                  );
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.activeTint,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: palette.activeBorder),
                      ),
                      child: Text(
                        settings.preferredRelayId == 'auto'
                            ? 'Auto'
                            : settings.preferredRelayId,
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
                ),
              ),
              _rowDivider(palette),

              // Windows Connection Mode
              _DesktopSettingRow(
                icon: AzadiIconId.tunMode,
                title: l10n.windowsConnectionModeTitle,
                subtitle: l10n.windowsConnectionModeSubtitle,
                bottomControl: AzadiSegmentedControl<WindowsConnectionMode>(
                  height: 34,
                  expanded: true,
                  selectedValue: settings.windowsConnectionMode,
                  onSelected: (m) {
                    playTap();
                    notifier.setWindowsConnectionMode(m);
                  },
                  options: [
                    (value: WindowsConnectionMode.tun, label: 'TUN'),
                    (
                      value: WindowsConnectionMode.systemProxy,
                      label: l10n.windowsModeSystemProxy,
                    ),
                    (
                      value: WindowsConnectionMode.localProxy,
                      label: l10n.windowsModeLocalProxy,
                    ),
                  ],
                ),
              ),
              _rowDivider(palette),

              // Background Service Install/Uninstall
              WindowsServiceActionTile(onBeforeAction: playTap),
              _rowDivider(palette),

              // Auto-Connect
              _DesktopSettingRow(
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
      ],
    );

    final colEnd = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeading(isFa ? 'شبکه' : 'Network'),
        AzadiSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              // Smart Routing
              _DesktopSettingRow(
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

              // Custom DNS (DoH / DoT)
              _DesktopSettingRow(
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
                    options: customDnsOptions(isFa),
                  );
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        settings.customDnsServer,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: palette.textSub,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const AzadiIcon(AzadiIconId.chevronForward, size: 16),
                  ],
                ),
              ),
              // Split Tunneling intentionally omitted in v1.0 per PRD & §12.1
            ],
          ),
        ),
        const SizedBox(height: 20),

        _SectionHeading(isFa ? 'پشتیبانی، حریم خصوصی و درباره' : 'Support, Privacy & About'),
        AzadiSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              // Invite Friends (official_links.website)
              _DesktopSettingRow(
                icon: AzadiIconId.shareReferral,
                title: isFa ? 'دعوت از دوستان' : 'Invite Friends',
                subtitle: isFa
                    ? 'اشتراک‌گذاری لینک رسمی Azadi VPN'
                    : 'Share Azadi VPN desktop & mobile links',
                onTap: () {
                  playTap();
                  showInviteFriendsModal(
                    context,
                    websiteUrl: remoteState.config.officialLinks.website,
                    isFa: isFa,
                  );
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isFa ? 'اشتراک' : 'Share',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const AzadiIcon(AzadiIconId.chevronForward, size: 16),
                  ],
                ),
              ),
              _rowDivider(palette),

              // Anonymous Diagnostics (Zero-IP opt-out)
              _DesktopSettingRow(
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

              // Signed Remote Config Status & Refresh
              _DesktopSettingRow(
                icon: AzadiIconId.refreshPing,
                title: l10n.remoteConfigStatusTitle,
                subtitle: formatRemoteSourceLabel(remoteState.source, l10n),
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

              // Check for Updates
              _DesktopSettingRow(
                icon: AzadiIconId.infoCircle,
                title: isFa ? 'بررسی بروزرسانی' : 'Check for Updates',
                subtitle: isFa
                    ? 'بررسی آخرین نسخه رسمی امضاشده'
                    : 'Verify latest signed desktop release',
                onTap: () {
                  playTap();
                  triggerManualUpdateCheck(
                    context: context,
                    ref: ref,
                    isFa: isFa,
                  );
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isFa ? 'بررسی' : 'Check',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const AzadiIcon(AzadiIconId.chevronForward, size: 16),
                  ],
                ),
              ),
              _rowDivider(palette),

              // About Azadi VPN (No-Logs • Open Source, real version)
              _DesktopSettingRow(
                icon: AzadiIconId.shieldProtected,
                title: isFa ? 'درباره Azadi VPN' : 'About Azadi VPN',
                subtitle: '${l10n.statusBadge} • Windows x64',
                trailing: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: palette.canvas,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.borderSubtle),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      'v${BrandConstants.appVersion}',
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: palette.textSub,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1020),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 760) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [colStart, const SizedBox(height: 20), colEnd],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: colStart),
                  const SizedBox(width: 22),
                  Expanded(child: colEnd),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _rowDivider(AzadiPaletteExtension p) =>
      Divider(height: 1, color: p.borderSubtle.withValues(alpha: 0.65));
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: palette.textSub,
        ),
      ),
    );
  }
}

class _DesktopSettingRow extends StatelessWidget {
  const _DesktopSettingRow({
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
    final row = Padding(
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
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: palette.textMain,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSub,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 12),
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

    if (onTap == null) return row;
    return AzadiHoverRegion(
      onTap: onTap,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        color: hovered
            ? palette.cardHover.withValues(alpha: 0.70)
            : Colors.transparent,
        child: row,
      ),
    );
  }
}

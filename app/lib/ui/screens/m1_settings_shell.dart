import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../platform/android/android_vpn_engine_adapter.dart';
import '../../platform/windows/windows_vpn_engine_adapter.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';

/// Minimal M1 Settings screen exposing Dark/Light theme switching, EN/FA (RTL)
/// language switching, and the 3 locked audio toggles + sound effect tests.
class M1SettingsShell extends ConsumerWidget {
  const M1SettingsShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final audio = ref.read(audioServiceProvider);
    final remoteState = ref.watch(remoteConfigProvider);
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    void playTapIfAllowed() {
      audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _SectionCard(
          icon: settings.themeMode == ThemeMode.dark
              ? AzadiIconId.themeMoon
              : AzadiIconId.themeSun,
          title: l10n.themeSectionTitle,
          child: Row(
            children: [
              Expanded(
                child: _ChoiceChipButton(
                  label: l10n.themeDark,
                  selected: settings.themeMode == ThemeMode.dark,
                  icon: AzadiIconId.themeMoon,
                  onTap: () {
                    playTapIfAllowed();
                    notifier.setThemeMode(ThemeMode.dark);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ChoiceChipButton(
                  label: l10n.themeLight,
                  selected: settings.themeMode == ThemeMode.light,
                  icon: AzadiIconId.themeSun,
                  onTap: () {
                    playTapIfAllowed();
                    notifier.setThemeMode(ThemeMode.light);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          icon: AzadiIconId.language,
          title: l10n.languageSectionTitle,
          child: Row(
            children: [
              Expanded(
                child: _ChoiceChipButton(
                  label: l10n.languageEnglish,
                  selected: settings.localeCode == 'en',
                  icon: AzadiIconId.language,
                  onTap: () {
                    playTapIfAllowed();
                    notifier.setLocaleCode('en');
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ChoiceChipButton(
                  label: l10n.languagePersian,
                  selected: settings.localeCode == 'fa',
                  icon: AzadiIconId.language,
                  onTap: () {
                    playTapIfAllowed();
                    notifier.setLocaleCode('fa');
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          icon: AzadiIconId.bell,
          title: l10n.audioSectionTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.audioConnectionAndAlerts,
                title: Text(
                  l10n.audioConnectionAlertsTitle,
                  style: textTheme.titleSmall,
                ),
                subtitle: Text(
                  l10n.audioConnectionAlertsSubtitle,
                  style: textTheme.bodySmall,
                ),
                onChanged: (value) {
                  notifier.setAudioConnectionAndAlerts(value);
                  playTapIfAllowed();
                },
              ),
              Divider(color: palette.borderStrong),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.audioSplashChime,
                title: Text(
                  l10n.audioSplashChimeTitle,
                  style: textTheme.titleSmall,
                ),
                subtitle: Text(
                  l10n.audioSplashChimeSubtitle,
                  style: textTheme.bodySmall,
                ),
                onChanged: (value) {
                  notifier.setAudioSplashChime(value);
                  playTapIfAllowed();
                },
              ),
              Divider(color: palette.borderStrong),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.audioTactileClicks,
                title: Text(
                  l10n.audioTactileClicksTitle,
                  style: textTheme.titleSmall,
                ),
                subtitle: Text(
                  l10n.audioTactileClicksSubtitle,
                  style: textTheme.bodySmall,
                ),
                onChanged: (value) {
                  notifier.setAudioTactileClicks(value);
                  if (value) {
                    audio.playFireAndForget(
                      AzadiSoundEffect.tap,
                      settings: settings.copyWith(audioTactileClicks: true),
                    );
                  }
                },
              ),
              const SizedBox(height: 12),
              Text(l10n.audioPreviewTitle, style: textTheme.labelMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _SoundPreviewChip(
                    label: l10n.soundSplash,
                    enabled: settings.audioSplashChime,
                    onPressed: () => audio.playFireAndForget(
                      AzadiSoundEffect.splash,
                      settings: settings,
                    ),
                  ),
                  _SoundPreviewChip(
                    label: l10n.soundConnected,
                    enabled: settings.audioConnectionAndAlerts,
                    onPressed: () => audio.playFireAndForget(
                      AzadiSoundEffect.connected,
                      settings: settings,
                    ),
                  ),
                  _SoundPreviewChip(
                    label: l10n.soundDisconnected,
                    enabled: settings.audioConnectionAndAlerts,
                    onPressed: () => audio.playFireAndForget(
                      AzadiSoundEffect.disconnected,
                      settings: settings,
                    ),
                  ),
                  _SoundPreviewChip(
                    label: l10n.soundError,
                    enabled: settings.audioConnectionAndAlerts,
                    onPressed: () => audio.playFireAndForget(
                      AzadiSoundEffect.error,
                      settings: settings,
                    ),
                  ),
                  _SoundPreviewChip(
                    label: l10n.soundNotification,
                    enabled: settings.audioConnectionAndAlerts,
                    onPressed: () => audio.playFireAndForget(
                      AzadiSoundEffect.notification,
                      settings: settings,
                    ),
                  ),
                  _SoundPreviewChip(
                    label: l10n.soundTap,
                    enabled: settings.audioTactileClicks,
                    onPressed: () => audio.playFireAndForget(
                      AzadiSoundEffect.tap,
                      settings: settings,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          icon: AzadiIconId.shieldProtected,
          title: l10n.vpnRoutingSectionTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.smartRouteEnabled,
                title: Text(
                  l10n.smartRouteTitle,
                  style: textTheme.titleSmall,
                ),
                subtitle: Text(
                  l10n.smartRouteSubtitle,
                  style: textTheme.bodySmall,
                ),
                onChanged: (value) {
                  notifier.setSmartRouteEnabled(value);
                  playTapIfAllowed();
                },
              ),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) ...[
                Divider(color: palette.borderStrong),
                const SizedBox(height: 6),
                Text(
                  l10n.windowsConnectionModeTitle,
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.windowsConnectionModeSubtitle,
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _ChoiceChipButton(
                        label: l10n.windowsModeTun,
                        selected: settings.windowsConnectionMode ==
                            WindowsConnectionMode.tun,
                        icon: AzadiIconId.shieldProtected,
                        onTap: () {
                          playTapIfAllowed();
                          notifier.setWindowsConnectionMode(
                            WindowsConnectionMode.tun,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ChoiceChipButton(
                        label: l10n.windowsModeSystemProxy,
                        selected: settings.windowsConnectionMode ==
                            WindowsConnectionMode.systemProxy,
                        icon: AzadiIconId.smartRoute,
                        onTap: () {
                          playTapIfAllowed();
                          notifier.setWindowsConnectionMode(
                            WindowsConnectionMode.systemProxy,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ChoiceChipButton(
                        label: l10n.windowsModeLocalProxy,
                        selected: settings.windowsConnectionMode ==
                            WindowsConnectionMode.localProxy,
                        icon: AzadiIconId.settings,
                        onTap: () {
                          playTapIfAllowed();
                          notifier.setWindowsConnectionMode(
                            WindowsConnectionMode.localProxy,
                          );
                        },
                      ),
                    ),
                  ],
                ),
                Divider(color: palette.borderStrong),
                _WindowsServiceStatusTile(
                  onBeforeAction: playTapIfAllowed,
                ),
              ],
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
                Divider(color: palette.borderStrong),
                const SizedBox(height: 8),
                Text(
                  l10n.androidKillSwitchTitle,
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.androidKillSwitchSubtitle,
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    playTapIfAllowed();
                    ref.read(androidVpnBridgeProvider).openAndroidVpnSettings();
                  },
                  icon: const AzadiIcon(
                    AzadiIconId.settings,
                    size: 18,
                    state: AzadiIconState.active,
                  ),
                  label: Text(l10n.openSystemVpnSettings),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          icon: AzadiIconId.homePortal,
          title: l10n.splashSectionTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.autoConnectOnLaunch,
                title: Text(
                  l10n.autoConnectTitle,
                  style: textTheme.titleSmall,
                ),
                subtitle: Text(
                  l10n.autoConnectSubtitle,
                  style: textTheme.bodySmall,
                ),
                onChanged: (value) {
                  notifier.setAutoConnectOnLaunch(value);
                  playTapIfAllowed();
                },
              ),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) ...[
                Divider(color: palette.borderStrong),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: settings.launchOnStartup,
                  title: Text(
                    l10n.launchOnStartupTitle,
                    style: textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    l10n.launchOnStartupSubtitle,
                    style: textTheme.bodySmall,
                  ),
                  onChanged: (value) {
                    notifier.setLaunchOnStartup(value);
                    playTapIfAllowed();
                  },
                ),
              ],
              Divider(color: palette.borderStrong),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.skipSplashScreen,
                title: Text(
                  l10n.skipSplashTitle,
                  style: textTheme.titleSmall,
                ),
                subtitle: Text(
                  l10n.skipSplashSubtitle,
                  style: textTheme.bodySmall,
                ),
                onChanged: (value) {
                  notifier.setSkipSplashScreen(value);
                  playTapIfAllowed();
                },
              ),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) ...[
                Divider(color: palette.borderStrong),
                const SizedBox(height: 6),
                Text(l10n.windowsSplashModeTitle, style: textTheme.titleSmall),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _ChoiceChipButton(
                        label: l10n.windowsSplashInWindow,
                        selected: settings.windowsSplashMode ==
                            WindowsSplashMode.inWindowSeamless,
                        icon: AzadiIconId.homePortal,
                        onTap: () {
                          playTapIfAllowed();
                          notifier.setWindowsSplashMode(
                            WindowsSplashMode.inWindowSeamless,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ChoiceChipButton(
                        label: l10n.windowsSplashFloatingCard,
                        selected: settings.windowsSplashMode ==
                            WindowsSplashMode.floatingCard,
                        icon: AzadiIconId.settings,
                        onTap: () {
                          playTapIfAllowed();
                          notifier.setWindowsSplashMode(
                            WindowsSplashMode.floatingCard,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          icon: AzadiIconId.lockSecure,
          title: l10n.diagnosticsSectionTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.anonymousDiagnosticsEnabled,
                title: Text(
                  l10n.anonymousDiagnosticsTitle,
                  style: textTheme.titleSmall,
                ),
                subtitle: Text(
                  l10n.anonymousDiagnosticsSubtitle,
                  style: textTheme.bodySmall,
                ),
                onChanged: (value) {
                  notifier.setAnonymousDiagnosticsEnabled(value);
                  playTapIfAllowed();
                },
              ),
              Divider(color: palette.borderStrong),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.remoteConfigStatusTitle,
                          style: textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          switch (remoteState.source) {
                            RemoteConfigSource.bundledDefault =>
                              l10n.remoteConfigSourceDefault,
                            RemoteConfigSource.verifiedCache =>
                              l10n.remoteConfigSourceCache,
                            RemoteConfigSource.verifiedRemote =>
                              l10n.remoteConfigSourceRemote,
                          },
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: remoteState.isFetching
                        ? null
                        : () {
                            playTapIfAllowed();
                            ref.read(remoteConfigProvider.notifier).refresh();
                          },
                    icon: const AzadiIcon(
                      AzadiIconId.refreshPing,
                      size: 16,
                      state: AzadiIconState.active,
                    ),
                    label: Text(l10n.remoteConfigRefreshButton),
                  ),
                ],
              ),
              Divider(color: palette.borderStrong),
              Text(l10n.officialLinksTitle, style: textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => launchSafeExternalHttpsUrl(
                      remoteState.config.officialLinks.donate,
                    ),
                    icon: const AzadiIcon(
                      AzadiIconId.donateHeart,
                      size: 16,
                      state: AzadiIconState.active,
                    ),
                    label: Text(l10n.donateButtonLabel),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => launchSafeExternalHttpsUrl(
                      remoteState.config.officialLinks.support,
                    ),
                    icon: const AzadiIcon(
                      AzadiIconId.supportChat,
                      size: 16,
                      state: AzadiIconState.active,
                    ),
                    label: Text(l10n.supportLinkLabel),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => launchSafeExternalHttpsUrl(
                      remoteState.config.officialLinks.privacyPolicy,
                    ),
                    icon: const AzadiIcon(
                      AzadiIconId.shieldProtected,
                      size: 16,
                      state: AzadiIconState.active,
                    ),
                    label: Text(l10n.privacyPolicyLinkLabel),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => launchSafeExternalHttpsUrl(
                      remoteState.config.officialLinks.website,
                    ),
                    icon: const AzadiIcon(
                      AzadiIconId.externalLink,
                      size: 16,
                      state: AzadiIconState.active,
                    ),
                    label: Text(l10n.websiteLinkLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  final AzadiIconId icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AzadiIcon(icon, size: 20, state: AzadiIconState.active),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: textTheme.titleMedium)),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _ChoiceChipButton extends StatelessWidget {
  const _ChoiceChipButton({
    required this.label,
    required this.selected,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AzadiIconId icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? palette.activeTint : palette.canvas,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? palette.iconActive : palette.borderStrong,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AzadiIcon(
              icon,
              size: 18,
              state: selected ? AzadiIconState.active : AzadiIconState.inactive,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelLarge?.copyWith(
                  fontSize: 12.5,
                  color: selected ? palette.iconActive : palette.textMain,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WindowsServiceStatusTile extends ConsumerStatefulWidget {
  const _WindowsServiceStatusTile({
    required this.onBeforeAction,
  });

  final VoidCallback onBeforeAction;

  @override
  ConsumerState<_WindowsServiceStatusTile> createState() =>
      _WindowsServiceStatusTileState();
}

class _WindowsServiceStatusTileState
    extends ConsumerState<_WindowsServiceStatusTile> {
  bool? _installed;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    try {
      final installed =
          await ref.read(windowsServicePipeClientProvider).isServiceInstalled();
      if (!mounted) return;
      setState(() => _installed = installed);
    } on Object {
      if (!mounted) return;
      setState(() => _installed = false);
    }
  }

  Future<void> _toggleInstall() async {
    widget.onBeforeAction();
    if (_busy) return;
    setState(() => _busy = true);
    final client = ref.read(windowsServicePipeClientProvider);
    try {
      if (_installed == true) {
        await client.uninstallWindowsService();
      } else {
        await client.installWindowsService();
      }
    } finally {
      await _refreshStatus();
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final installed = _installed ?? false;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.windowsServiceTitle, style: textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  installed
                      ? l10n.windowsServiceInstalled
                      : l10n.windowsServiceNotInstalled,
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: _busy ? null : _toggleInstall,
            child: Text(
              installed
                  ? l10n.windowsServiceUninstallBtn
                  : l10n.windowsServiceInstallBtn,
            ),
          ),
        ],
      ),
    );
  }
}

class _SoundPreviewChip extends StatelessWidget {
  const _SoundPreviewChip({
    required this.label,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return OutlinedButton(
      onPressed: enabled ? onPressed : null,
      child: Text(
        label,
        style: TextStyle(
          color: enabled ? palette.textMain : palette.iconDisabled,
        ),
      ),
    );
  }
}

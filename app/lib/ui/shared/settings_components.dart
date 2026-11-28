import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/remote_config/update_service.dart';
import '../../platform/windows/windows_vpn_engine_adapter.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_ui_primitives.dart';
import '../theme/azadi_colors.dart';

/// Shared Windows Background Service status tile (M4) reused cleanly across UI.
class WindowsServiceActionTile extends ConsumerStatefulWidget {
  const WindowsServiceActionTile({
    super.key,
    required this.onBeforeAction,
    this.horizontalPadding = 16,
  });

  final VoidCallback onBeforeAction;
  final double horizontalPadding;

  @override
  ConsumerState<WindowsServiceActionTile> createState() =>
      _WindowsServiceActionTileState();
}

class _WindowsServiceActionTileState
    extends ConsumerState<WindowsServiceActionTile> {
  bool? _installed;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.windows ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    final client = ref.read(windowsServicePipeClientProvider);
    final installed = await client.isServiceInstalled();
    if (mounted) {
      setState(() => _installed = installed);
    }
  }

  Future<void> _toggleServiceInstall() async {
    widget.onBeforeAction();
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final client = ref.read(windowsServicePipeClientProvider);
      if (_installed == true) {
        await client.uninstallWindowsService();
      } else {
        await client.installWindowsService();
      }
      await _refreshStatus();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final installed = _installed == true;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: widget.horizontalPadding,
        vertical: 12,
      ),
      child: Row(
        children: [
          AzadiIcon(
            AzadiIconId.shieldProtected,
            size: 20,
            state: installed ? AzadiIconState.active : AzadiIconState.inactive,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.windowsServiceTitle,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  installed
                      ? l10n.windowsServiceInstalled
                      : l10n.windowsServiceNotInstalled,
                  style: TextStyle(fontSize: 12.5, color: palette.textSub),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: _busy ? null : _toggleServiceInstall,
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

/// Shared Settings picker dialog/sheet for DNS, Preferred Stage 1 Engine,
/// Appearance, Language, Sound Effects (3 toggles + preview), and Invite Friends.
Future<void> showSettingsChoiceModal<T>({
  required BuildContext context,
  required String title,
  required List<({T value, String label, String description})> options,
  required T selectedValue,
  required ValueChanged<T> onSelected,
  bool asBottomSheet = false,
}) async {
  if (asBottomSheet) {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        final palette = ctx.azadiColors;
        return Container(
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: palette.borderStrong),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.borderStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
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
                const SizedBox(height: 10),
                for (final opt in options) ...[
                  _PickerOptionTile(
                    label: opt.label,
                    description: opt.description,
                    selected: opt.value == selectedValue,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      onSelected(opt.value);
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        );
      },
    );
    return;
  }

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
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final opt in options) ...[
                _PickerOptionTile(
                  label: opt.label,
                  description: opt.description,
                  selected: opt.value == selectedValue,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onSelected(opt.value);
                  },
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _PickerOptionTile extends StatelessWidget {
  const _PickerOptionTile({
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiSurfaceCard(
      onTap: onTap,
      highlighted: selected,
      backgroundColor: selected ? palette.activeTint : palette.canvas,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: selected ? palette.accent : palette.textMain,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(fontSize: 12, color: palette.textSub),
                ),
              ],
            ),
          ),
          if (selected)
            const AzadiIcon(
              AzadiIconId.check,
              size: 18,
              state: AzadiIconState.active,
            ),
        ],
      ),
    );
  }
}

/// Shared 3-toggle Audio modal (`connectionAndAlerts`, `splashChime`,
/// `tactileClicks` + 6-sound preview strip) per `docs/02` §10, §11.1 & §12.1.
Future<void> showSoundEffectsModal({
  required BuildContext context,
  bool asBottomSheet = false,
}) async {
  Widget buildBody(BuildContext ctx) => const _SoundEffectsModalContent();
  if (asBottomSheet) {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        final palette = ctx.azadiColors;
        return Container(
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: palette.borderStrong),
          ),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: SafeArea(top: false, child: buildBody(ctx)),
        );
      },
    );
    return;
  }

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
        content: SizedBox(width: 460, child: buildBody(ctx)),
      );
    },
  );
}

class _SoundEffectsModalContent extends ConsumerWidget {
  const _SoundEffectsModalContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final audio = ref.read(audioServiceProvider);

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AzadiIcon(
                AzadiIconId.bell,
                size: 20,
                state: AzadiIconState.active,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.audioSectionTitle,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const AzadiIcon(AzadiIconId.close, size: 16),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: settings.audioConnectionAndAlerts,
            title: Text(l10n.audioConnectionAlertsTitle),
            subtitle: Text(l10n.audioConnectionAlertsSubtitle),
            onChanged: (v) {
              notifier.setAudioConnectionAndAlerts(v);
              audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);
            },
          ),
          Divider(color: palette.borderSubtle),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: settings.audioSplashChime,
            title: Text(l10n.audioSplashChimeTitle),
            subtitle: Text(l10n.audioSplashChimeSubtitle),
            onChanged: (v) {
              notifier.setAudioSplashChime(v);
              audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);
            },
          ),
          Divider(color: palette.borderSubtle),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: settings.audioTactileClicks,
            title: Text(l10n.audioTactileClicksTitle),
            subtitle: Text(l10n.audioTactileClicksSubtitle),
            onChanged: (v) {
              notifier.setAudioTactileClicks(v);
              if (v) {
                audio.playFireAndForget(
                  AzadiSoundEffect.tap,
                  settings: settings.copyWith(audioTactileClicks: true),
                );
              }
            },
          ),
          const SizedBox(height: 10),
          Text(
            l10n.audioPreviewTitle,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: palette.textSub,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in <(AzadiSoundEffect effect, String label)>[
                (AzadiSoundEffect.splash, l10n.soundSplash),
                (AzadiSoundEffect.connected, l10n.soundConnected),
                (AzadiSoundEffect.disconnected, l10n.soundDisconnected),
                (AzadiSoundEffect.error, l10n.soundError),
                (AzadiSoundEffect.notification, l10n.soundNotification),
                (AzadiSoundEffect.tap, l10n.soundTap),
              ])
                OutlinedButton(
                  onPressed: () => audio.playFireAndForget(
                    s.$1,
                    settings: settings,
                  ),
                  child: Text(s.$2),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shared Invite Friends / Share Azadi VPN modal linking strictly to
/// `official_links.website` (`https://azadivpn.me` — never `azadivpn.org`).
Future<void> showInviteFriendsModal(
  BuildContext context, {
  required String websiteUrl,
  required bool isFa,
}) async {
  final palette = context.azadiColors;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: palette.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.borderStrong),
      ),
      title: Row(
        children: [
          const AzadiIcon(
            AzadiIconId.shareReferral,
            size: 20,
            state: AzadiIconState.active,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isFa ? 'دعوت از دوستان' : 'Invite Friends to Azadi VPN',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.textMain,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isFa
                ? 'لینک رسمی دانلود اندروید و ویندوز Azadi VPN را با دوستان خود به اشتراک بگذارید:'
                : 'Share the official Azadi VPN download website with friends:',
            style: TextStyle(fontSize: 13, color: palette.textSub),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: palette.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.borderSubtle),
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                websiteUrl,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.accent,
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: websiteUrl));
            Navigator.of(ctx).pop();
          },
          icon: const AzadiIcon(AzadiIconId.copy, size: 15),
          label: Text(isFa ? 'کپی لینک' : 'Copy Link'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(ctx).pop();
            launchSafeExternalHttpsUrl(websiteUrl);
          },
          child: Text(isFa ? 'باز کردن سایت' : 'Open Website'),
        ),
      ],
    ),
  );
}

/// Helper to execute optional/available update check + launch with user-visible
/// status feedback.
Future<void> triggerManualUpdateCheck({
  required BuildContext context,
  required WidgetRef ref,
  required bool isFa,
}) async {
  final l10n = AppLocalizations.of(context);
  await ref.read(remoteConfigProvider.notifier).refresh();
  if (!context.mounted) return;
  final eval = ref.read(appUpdateEvaluationProvider);
  if (eval.level == UpdateGateLevel.upToDate) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isFa
              ? 'نسخه شما (${eval.currentVersion}) بروز است.'
              : 'Azadi VPN (${eval.currentVersion}) is up to date.',
        ),
      ),
    );
    return;
  }
  final updateService = ref.read(updateServiceProvider);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await updateService.performAndroidUpdate(evaluation: eval);
  } else {
    await updateService.downloadVerifyAndRunWindowsUpdate(
      windowsInfo: eval.platformInfo,
    );
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(l10n.optionalUpdateTitle(eval.platformInfo.latestVersion)),
    ),
  );
}

List<({String value, String label, String description})> stage1ProtocolOptions(
  bool isFa,
) =>
    <({String value, String label, String description})>[
      (
        value: 'auto',
        label: isFa ? 'هوشمند (Auto Multi-Core)' : 'Auto (Multi-Core)',
        description: isFa
            ? 'انتخاب خودکار بین Aether، Psiphon، Tor و نود اضطراری'
            : 'Automatic chain: Aether MASQUE -> WG -> Psiphon -> Tor',
      ),
      (
        value: 'aether_masque',
        label: 'Aether MASQUE',
        description: isFa
            ? 'تونل اصلی ضدسانسور روی HTTP/3 و HTTP/2 با Fragment'
            : 'Primary anti-censorship WARP MASQUE H3/H2 relay',
      ),
      (
        value: 'aether_wg',
        label: 'Aether WireGuard',
        description: isFa
            ? 'تونل پرسرعت مبتنی بر WireGuard'
            : 'High-speed WireGuard WARP transport',
      ),
      (
        value: 'psiphon',
        label: 'Psiphon',
        description: isFa
            ? 'مسیر پشتیبان شبکه جهانی Psiphon'
            : 'Multi-transport anti-censorship Psiphon relay',
      ),
      (
        value: 'tor',
        label: 'Tor (Lyrebird)',
        description: isFa
            ? 'مسیر مقاوم obfs4 و Snowflake با هسته Tor'
            : 'Onion-routed Tor pluggable transport fallback',
      ),
    ];

List<({String value, String label, String description})> customDnsOptions(
  bool isFa,
) =>
    <({String value, String label, String description})>[
      (
        value: '1.1.1.1',
        label: '1.1.1.1 (Cloudflare DoH)',
        description: isFa
            ? 'DNS رمزنگاری‌شده Cloudflare داخل تونل'
            : 'Cloudflare encrypted DNS-over-HTTPS',
      ),
      (
        value: '8.8.8.8',
        label: '8.8.8.8 (Google DoH)',
        description: isFa
            ? 'DNS رمزنگاری‌شده عمومی گوگل داخل تونل'
            : 'Google public encrypted DNS-over-HTTPS',
      ),
      (
        value: '9.9.9.9',
        label: '9.9.9.9 (Quad9 DoT)',
        description: isFa
            ? 'DNS ایمن با فیلتر امنیتی Quad9'
            : 'Quad9 security-filtered DNS-over-TLS',
      ),
    ];

String formatRemoteSourceLabel(RemoteConfigSource source, AppLocalizations l10n) {
  return switch (source) {
    RemoteConfigSource.bundledDefault => l10n.remoteConfigSourceDefault,
    RemoteConfigSource.verifiedCache => l10n.remoteConfigSourceCache,
    RemoteConfigSource.verifiedRemote => l10n.remoteConfigSourceRemote,
  };
}

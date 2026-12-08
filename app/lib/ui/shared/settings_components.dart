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
import '../shared/azadi_formatters.dart';
import '../shared/azadi_ui_primitives.dart';
import '../theme/azadi_colors.dart';

/// Smooth Stitch-aligned secondary action button used in Settings rows
/// (`Install Service` / `Uninstall Service` / `Refresh Now`) without dark Material
/// ink flash in Light theme.
class AzadiSecondaryActionButton extends StatelessWidget {
  const AzadiSecondaryActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.enabled = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final canTap = enabled && onPressed != null;
    return Opacity(
      opacity: canTap ? 1.0 : 0.55,
      child: AzadiHoverRegion(
        onTap: canTap ? onPressed : null,
        borderRadius: BorderRadius.circular(10),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: hovered ? palette.canvasHover : palette.canvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: hovered
                  ? palette.ctaBackground.withValues(alpha: 0.50)
                  : palette.borderStrong,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: palette.textMain,
            ),
          ),
        ),
      ),
    );
  }
}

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

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: widget.horizontalPadding,
          vertical: 14,
        ),
        child: Row(
          children: [
            AzadiIcon(
              AzadiIconId.shieldProtected,
              size: 20,
              color: palette.textSub,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    l10n.windowsServiceTitle,
                    style: TextStyle(
                      fontSize: 15,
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
            const SizedBox(width: 12),
            AzadiSecondaryActionButton(
              enabled: !_busy,
              onPressed: _toggleServiceInstall,
              label: installed
                  ? l10n.windowsServiceUninstallBtn
                  : l10n.windowsServiceInstallBtn,
            ),
          ],
        ),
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
                    AzadiHoverRegion(
                      onTap: () => Navigator.of(ctx).pop(),
                      borderRadius: BorderRadius.circular(8),
                      builder: (context, hovered) => AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: hovered
                              ? palette.softHover
                              : palette.softHoverRest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: const AzadiIcon(AzadiIconId.close, size: 15),
                      ),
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
              AzadiHoverRegion(
                onTap: () => Navigator.of(context).pop(),
                borderRadius: BorderRadius.circular(8),
                builder: (context, hovered) => AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: hovered ? palette.softHover : palette.softHoverRest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: const AzadiIcon(AzadiIconId.close, size: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _SoundToggleModalRow(
            title: l10n.audioConnectionAlertsTitle,
            subtitle: l10n.audioConnectionAlertsSubtitle,
            value: settings.audioConnectionAndAlerts,
            onChanged: (v) {
              notifier.setAudioConnectionAndAlerts(v);
              audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);
            },
          ),
          Divider(color: palette.borderStrong.withValues(alpha: 0.60)),
          _SoundToggleModalRow(
            title: l10n.audioSplashChimeTitle,
            subtitle: l10n.audioSplashChimeSubtitle,
            value: settings.audioSplashChime,
            onChanged: (v) {
              notifier.setAudioSplashChime(v);
              audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);
            },
          ),
          Divider(color: palette.borderStrong.withValues(alpha: 0.60)),
          _SoundToggleModalRow(
            title: l10n.audioTactileClicksTitle,
            subtitle: l10n.audioTactileClicksSubtitle,
            value: settings.audioTactileClicks,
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
          const SizedBox(height: 12),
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
                AzadiSecondaryActionButton(
                  onPressed: () => audio.playFireAndForget(
                    s.$1,
                    settings: settings,
                  ),
                  label: s.$2,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SoundToggleModalRow extends StatelessWidget {
  const _SoundToggleModalRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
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
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.textSub,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          AzadiSwitchPill(
            value: value,
            semanticLabel: title,
            onChanged: onChanged,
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
        AzadiSecondaryActionButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: websiteUrl));
            Navigator.of(ctx).pop();
          },
          label: isFa ? 'کپی لینک' : 'Copy Link',
        ),
        AzadiHoverRegion(
          onTap: () {
            Navigator.of(ctx).pop();
            launchSafeExternalHttpsUrl(websiteUrl);
          },
          borderRadius: BorderRadius.circular(10),
          builder: (context, hovered) => AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: hovered
                  ? palette.ctaBackground.withValues(alpha: 0.90)
                  : palette.ctaBackground,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              isFa ? 'باز کردن سایت' : 'Open Website',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: palette.onCta,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

enum _InlineUpdateCheckPhase {
  idle,
  checking,
  upToDate,
  updateAvailable,
  error,
}

/// Stitch-aligned `Check for Updates` row showing live inline states
/// (`Checking...` -> `Up to date` / `Update` / `Retry`) directly on the row.
class AzadiCheckUpdatesRow extends ConsumerStatefulWidget {
  const AzadiCheckUpdatesRow({
    super.key,
    required this.onBeforeAction,
    this.compact = false,
  });

  final VoidCallback onBeforeAction;
  final bool compact;

  @override
  ConsumerState<AzadiCheckUpdatesRow> createState() =>
      _AzadiCheckUpdatesRowState();
}

class _AzadiCheckUpdatesRowState extends ConsumerState<AzadiCheckUpdatesRow> {
  _InlineUpdateCheckPhase _phase = _InlineUpdateCheckPhase.idle;
  bool _applyingUpdate = false;

  Future<void> _runCheck() async {
    if (_phase == _InlineUpdateCheckPhase.checking || _applyingUpdate) return;
    widget.onBeforeAction();
    setState(() => _phase = _InlineUpdateCheckPhase.checking);

    final ok = await ref.read(remoteConfigProvider.notifier).refresh();
    if (!mounted) return;
    if (!ok) {
      setState(() => _phase = _InlineUpdateCheckPhase.error);
      return;
    }

    final eval = ref.read(appUpdateEvaluationProvider);
    setState(() {
      _phase = eval.level == UpdateGateLevel.upToDate
          ? _InlineUpdateCheckPhase.upToDate
          : _InlineUpdateCheckPhase.updateAvailable;
    });
  }

  Future<void> _installUpdate() async {
    if (_applyingUpdate) return;
    widget.onBeforeAction();
    setState(() => _applyingUpdate = true);
    try {
      final eval = ref.read(appUpdateEvaluationProvider);
      final updateService = ref.read(updateServiceProvider);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await updateService.performAndroidUpdate(evaluation: eval);
      } else {
        await updateService.downloadVerifyAndRunWindowsUpdate(
          windowsInfo: eval.platformInfo,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _applyingUpdate = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final eval = ref.watch(appUpdateEvaluationProvider);

    final String subtitle = switch (_phase) {
      _InlineUpdateCheckPhase.idle => isFa
          ? (widget.compact
              ? 'بررسی آخرین نسخه رسمی'
              : 'بررسی آخرین نسخه رسمی امضاشده')
          : (widget.compact
              ? 'Check latest official release'
              : 'Verify latest signed desktop release'),
      _InlineUpdateCheckPhase.checking => isFa
          ? 'در حال بررسی آخرین نسخه رسمی...'
          : 'Checking for latest signed release...',
      _InlineUpdateCheckPhase.upToDate => isFa
          ? 'نسخه ${AzadiFormatters.localizeDigits(eval.currentVersion, isFa: true)} جدیدترین نسخه منتشرشده است'
          : 'Azadi VPN v${eval.currentVersion} is the latest version',
      _InlineUpdateCheckPhase.updateAvailable => isFa
          ? 'نسخه ${AzadiFormatters.localizeDigits(eval.platformInfo.latestVersion, isFa: true)} آماده دریافت است'
          : 'Version ${eval.platformInfo.latestVersion} is available',
      _InlineUpdateCheckPhase.error => isFa
          ? 'خطا در بررسی نسخه — اتصال را بررسی کنید'
          : 'Unable to reach update server',
    };

    final connectedColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);
    final connectingColor = palette.isDark
        ? AzadiColors.statusConnecting
        : const Color(0xFFB45309);
    final errorColor = palette.isDark
        ? AzadiColors.statusError
        : const Color(0xFFB91C1C);

    final Widget trailing = switch (_phase) {
      _InlineUpdateCheckPhase.idle => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isFa ? 'بررسی' : 'Check',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: palette.isDark
                    ? palette.accent
                    : AzadiColors.primary600,
              ),
            ),
            const SizedBox(width: 8),
            AzadiIcon(
              AzadiIconId.chevronForward,
              size: 16,
              color: palette.textSub,
            ),
          ],
        ),
      _InlineUpdateCheckPhase.checking => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: connectingColor,
              ),
            ),
            const SizedBox(width: 7),
            Text(
              isFa ? 'در حال بررسی...' : 'Checking...',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: connectingColor,
              ),
            ),
          ],
        ),
      _InlineUpdateCheckPhase.upToDate => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AzadiColors.statusConnected.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: AzadiColors.statusConnected.withValues(alpha: 0.36),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AzadiIcon(
                AzadiIconId.check,
                size: 13,
                color: connectedColor,
              ),
              const SizedBox(width: 5),
              Text(
                isFa ? 'به‌روز است' : 'Up to date',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: connectedColor,
                ),
              ),
            ],
          ),
        ),
      _InlineUpdateCheckPhase.updateAvailable => AzadiSecondaryActionButton(
          enabled: !_applyingUpdate,
          onPressed: _installUpdate,
          label: isFa ? 'بروزرسانی' : 'Update',
        ),
      _InlineUpdateCheckPhase.error => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AzadiColors.statusError.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: AzadiColors.statusError.withValues(alpha: 0.34),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AzadiIcon(
                AzadiIconId.refreshPing,
                size: 13,
                color: errorColor,
              ),
              const SizedBox(width: 5),
              Text(
                isFa ? 'تلاش مجدد' : 'Retry',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: errorColor,
                ),
              ),
            ],
          ),
        ),
    };

    final VoidCallback? rowTap = switch (_phase) {
      _InlineUpdateCheckPhase.checking => null,
      _InlineUpdateCheckPhase.updateAvailable => _installUpdate,
      _ => _runCheck,
    };

    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: widget.compact ? 54 : 60),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? 14 : 16,
          vertical: widget.compact ? 12 : 14,
        ),
        child: Row(
          children: [
            AzadiIcon(
              AzadiIconId.infoCircle,
              size: widget.compact ? 19 : 20,
              color: palette.textSub,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    isFa ? 'بررسی بروزرسانی' : 'Check for Updates',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: widget.compact ? 14 : 15,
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
                      fontSize: widget.compact ? 11.5 : 12.5,
                      color: palette.textSub,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            trailing,
          ],
        ),
      ),
    );

    return AzadiHoverRegion(
      onTap: rowTap,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        color: hovered ? palette.softHover : palette.softHoverRest,
        child: content,
      ),
    );
  }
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
            ? 'انتخاب خودکار بین Aether MASQUE، WireGuard و نود اضطراری'
            : 'Automatic chain: Aether MASQUE -> WG -> Rescue',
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
        value: 'global_reality',
        label: 'VLESS + Reality',
        description: isFa
            ? 'تونل مستقیم ضدتحریم از طریق نود امضاشده'
            : 'Direct anti-sanction signed VLESS + Reality relay',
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

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/settings/settings_provider.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/remote_config/announcement_service.dart';
import '../../../core/remote_config/update_service.dart';
import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../theme/azadi_colors.dart';

/// Mandatory non-dismissible Forced Update gate displayed whenever
/// `current_version < min_required_version` (`docs/03` §4.2).
class ForcedUpdateBlockingScreen extends ConsumerStatefulWidget {
  const ForcedUpdateBlockingScreen({
    super.key,
    required this.evaluation,
  });

  final AppUpdateEvaluation evaluation;

  @override
  ConsumerState<ForcedUpdateBlockingScreen> createState() =>
      _ForcedUpdateBlockingScreenState();
}

class _ForcedUpdateBlockingScreenState
    extends ConsumerState<ForcedUpdateBlockingScreen> {
  bool _busy = false;
  double? _progress;
  String? _statusMessage;

  Future<void> _startUpdate() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _progress = null;
      _statusMessage = null;
    });

    final service = ref.read(updateServiceProvider);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await service.performAndroidUpdate(evaluation: widget.evaluation);
      if (mounted) {
        setState(() => _busy = false);
      }
      return;
    }

    final result = await service.downloadVerifyAndRunWindowsUpdate(
      windowsInfo: widget.evaluation.platformInfo,
      onProgress: (p) {
        if (mounted) {
          setState(() => _progress = p);
        }
      },
    );
    if (mounted) {
      setState(() {
        _busy = false;
        _statusMessage = result.ok ? null : result.errorReason;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final locale = ref.watch(settingsProvider).locale;
    final textTheme = Theme.of(context).textTheme;
    final notes = widget.evaluation.platformInfo.releaseNotes.resolve(locale);

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: palette.canvasDeep,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: AzadiColors.statusError.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: AzadiIcon(
                          AzadiIconId.download,
                          size: 30,
                          state: AzadiIconState.active,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      l10n.forcedUpdateTitle,
                      textAlign: TextAlign.center,
                      style: textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.forcedUpdateBody(
                        widget.evaluation.currentVersion,
                        widget.evaluation.platformInfo.minRequiredVersion,
                      ),
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(color: palette.textSub),
                    ),
                    if (notes.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: palette.canvas,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: palette.borderStrong),
                        ),
                        child: Text(notes, style: textTheme.bodySmall),
                      ),
                    ],
                    if (_progress != null) ...[
                      const SizedBox(height: 14),
                      LinearProgressIndicator(value: _progress),
                    ],
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _statusMessage!,
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall?.copyWith(
                          color: AzadiColors.statusError,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _startUpdate,
                        icon: const AzadiIcon(
                          AzadiIconId.download,
                          size: 18,
                          state: AzadiIconState.active,
                        ),
                        label: Text(
                          _busy ? l10n.updatingLabel : l10n.updateNowButton,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Non-blocking Optional Update prompt displayed on Home when a newer release
/// exists (`current_version < latest_version`) without locking out VPN usage.
class OptionalUpdateBannerCard extends ConsumerStatefulWidget {
  const OptionalUpdateBannerCard({
    super.key,
    required this.evaluation,
    required this.onDismissed,
  });

  final AppUpdateEvaluation evaluation;
  final VoidCallback onDismissed;

  @override
  ConsumerState<OptionalUpdateBannerCard> createState() =>
      _OptionalUpdateBannerCardState();
}

class _OptionalUpdateBannerCardState
    extends ConsumerState<OptionalUpdateBannerCard> {
  bool _busy = false;
  String? _statusMsg;

  Future<void> _onUpdatePressed() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    final service = ref.read(updateServiceProvider);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await service.performAndroidUpdate(evaluation: widget.evaluation);
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (widget.evaluation.platformInfo.hasValidSha256) {
      final res = await service.downloadVerifyAndRunWindowsUpdate(
        windowsInfo: widget.evaluation.platformInfo,
      );
      if (mounted) {
        setState(() {
          _busy = false;
          _statusMsg = res.ok ? null : res.errorReason;
        });
      }
    } else {
      await launchSafeExternalHttpsUrl(
        widget.evaluation.platformInfo.windowsDownloadUrl,
      );
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(settingsProvider).locale;
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;
    final notes = widget.evaluation.platformInfo.releaseNotes.resolve(locale);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.activeBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const AzadiIcon(
                  AzadiIconId.shieldProtected,
                  size: 20,
                  state: AzadiIconState.active,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.optionalUpdateTitle(
                      widget.evaluation.platformInfo.latestVersion,
                    ),
                    style: textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: l10n.dismissLabel,
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onDismissed,
                  icon: const AzadiIcon(AzadiIconId.close, size: 18),
                ),
              ],
            ),
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(notes, style: textTheme.bodySmall),
            ],
            if (_statusMsg != null) ...[
              const SizedBox(height: 6),
              Text(
                _statusMsg!,
                style: textTheme.bodySmall?.copyWith(color: AzadiColors.statusError),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                onPressed: _busy ? null : _onUpdatePressed,
                child: Text(_busy ? l10n.updatingLabel : l10n.updateNowButton),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

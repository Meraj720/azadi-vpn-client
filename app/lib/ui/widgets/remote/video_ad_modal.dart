import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/remote_config/announcement_service.dart';
import '../../../core/remote_config/remote_config_models.dart';
import '../../../core/remote_config/telemetry_service.dart';
import '../../../config/settings/settings_provider.dart';
import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../theme/azadi_colors.dart';

/// Dismissible Stage 1 Video Popup modal (`ads.video`) powered by
/// `video_player` + `video_player_win` (Windows Media Foundation, zero extra
/// FFmpeg binary bloat).
///
/// Features countdown skip button (`skip_after_seconds`), mute toggle, explicit
/// `Sponsored / حامی پروژه` badge, and silent failure if media fails offline.
class VideoPopupAdModal extends ConsumerStatefulWidget {
  const VideoPopupAdModal({
    super.key,
    required this.ad,
  });

  final RemoteVideoAd ad;

  @override
  ConsumerState<VideoPopupAdModal> createState() => _VideoPopupAdModalState();
}

class _VideoPopupAdModalState extends ConsumerState<VideoPopupAdModal> {
  VideoPlayerController? _controller;
  Timer? _skipTimer;
  int _secondsRemaining = 5;
  bool _muted = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _secondsRemaining = widget.ad.skipAfterSeconds;
    _startSkipCountdown();
    unawaited(_initVideo());
  }

  void _startSkipCountdown() {
    _skipTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        setState(() => _secondsRemaining = 0);
      } else {
        setState(() => _secondsRemaining -= 1);
      }
    });
  }

  Future<void> _initVideo() async {
    if (!isSafeHttpsUrl(widget.ad.videoUrl)) {
      if (mounted) Navigator.of(context).pop();
      return;
    }

    try {
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(widget.ad.videoUrl),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _controller = ctrl;
      await ctrl.initialize().timeout(const Duration(seconds: 8));
      await ctrl.setLooping(true);
      await ctrl.play();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() => _ready = true);

      await ref.read(settingsRepositoryProvider).recordAdImpressionEpoch(
            widget.ad.campaignId,
            DateTime.now().toUtc().millisecondsSinceEpoch,
          );
      unawaited(
        ref.read(telemetryServiceProvider).sendAdEvent(
              campaignId: widget.ad.campaignId,
              slotType: 'video',
              action: 'impression',
            ),
      );
    } on Object {
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _toggleMute() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    final next = !_muted;
    await ctrl.setVolume(next ? 0.0 : 1.0);
    if (mounted) {
      setState(() => _muted = next);
    }
  }

  Future<void> _handleClick() async {
    if (!isSafeHttpsUrl(widget.ad.clickUrl)) return;
    unawaited(
      ref.read(telemetryServiceProvider).sendAdEvent(
            campaignId: widget.ad.campaignId,
            slotType: 'video',
            action: 'click',
          ),
    );
    await launchSafeExternalHttpsUrl(widget.ad.clickUrl);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _skipTimer?.cancel();
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final textTheme = Theme.of(context).textTheme;
    final canSkip = _secondsRemaining <= 0;

    return PopScope(
      canPop: canSkip,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.activeTint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        l10n.sponsoredBadge,
                        style: textTheme.labelSmall?.copyWith(
                          color: palette.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _toggleMute,
                      icon: AzadiIcon(
                        _muted ? AzadiIconId.bell : AzadiIconId.bell,
                        size: 16,
                        state: _muted
                            ? AzadiIconState.inactive
                            : AzadiIconState.active,
                      ),
                      label: Text(_muted ? l10n.unmuteLabel : l10n.muteLabel),
                    ),
                    TextButton(
                      onPressed: canSkip ? () => Navigator.of(context).pop() : null,
                      child: Text(
                        canSkip
                            ? l10n.skipAdLabel
                            : l10n.skipAdCountdown(_secondsRemaining),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    aspectRatio: (_ready && _controller != null)
                        ? (_controller!.value.aspectRatio > 0
                            ? _controller!.value.aspectRatio
                            : 16 / 9)
                        : 16 / 9,
                    child: _ready && _controller != null
                        ? VideoPlayer(_controller!)
                        : (isSafeHttpsUrl(widget.ad.posterUrl)
                            ? Image.network(
                                widget.ad.posterUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (c, e, s) => const Center(
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            : const Center(child: CircularProgressIndicator())),
                  ),
                ),
                if (isSafeHttpsUrl(widget.ad.clickUrl)) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _handleClick,
                      child: Text(l10n.learnMoreLabel),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

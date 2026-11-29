import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/app_settings.dart';
import '../../platform/audio/platform_audio_bridge.dart';
import 'sound_effect.dart';

/// Coordinates Azadi VPN sound effects against the 3 user audio toggles and
/// OS-level Silent / DND / Focus Assist policies.
class AzadiAudioService {
  AzadiAudioService(this._bridge);

  final PlatformAudioBridge _bridge;

  bool isEnabledForEffect(AzadiSoundEffect effect, AppSettings settings) {
    return switch (effect) {
      AzadiSoundEffect.splash => settings.audioSplashChime,
      AzadiSoundEffect.tap => settings.audioTactileClicks,
      AzadiSoundEffect.connected ||
      AzadiSoundEffect.disconnected ||
      AzadiSoundEffect.error ||
      AzadiSoundEffect.notification =>
        settings.audioConnectionAndAlerts,
    };
  }

  Future<void> preloadSplash() => _bridge.preloadEffect(AzadiSoundEffect.splash);

  Future<bool> play(
    AzadiSoundEffect effect, {
    required AppSettings settings,
  }) async {
    if (!isEnabledForEffect(effect, settings)) {
      return false;
    }
    return _bridge.play(effect);
  }

  void playFireAndForget(
    AzadiSoundEffect effect, {
    required AppSettings settings,
  }) {
    unawaited(play(effect, settings: settings));
  }
}

final platformAudioBridgeProvider = Provider<PlatformAudioBridge>((ref) {
  final bridge = PlatformAudioBridge();
  ref.onDispose(() {
    unawaited(bridge.dispose());
  });
  return bridge;
});

final audioServiceProvider = Provider<AzadiAudioService>((ref) {
  return AzadiAudioService(ref.watch(platformAudioBridgeProvider));
});

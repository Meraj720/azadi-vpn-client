import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/audio/sound_effect.dart';

/// OS-specific audio implementation:
/// - Android: native Kotlin `SoundPool` (`res/raw/azadi_*.ogg`) on
///   `USAGE_MEDIA` (`STREAM_MUSIC`) with `AUDIOFOCUS_NONE` and Media-volume /
///   Silent / DND checks via `MethodChannel`.
/// - Windows: `audioplayers` low-latency WAV playback gated by native C++
///   Windows Focus Assist / Quiet Hours / Mute checks via `MethodChannel`.
class PlatformAudioBridge {
  PlatformAudioBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('me.azadivpn.app/audio');

  final MethodChannel _channel;
  final Map<AzadiSoundEffect, AudioPlayer> _windowsPlayers = {};
  final Set<AzadiSoundEffect> _windowsPlayInFlight = <AzadiSoundEffect>{};
  final Map<AzadiSoundEffect, DateTime> _lastPlayAt =
      <AzadiSoundEffect, DateTime>{};
  static const Duration _rapidTapAudioCooldown = Duration(milliseconds: 90);

  Future<bool> isOsAudioAllowed() async {
    if (kIsWeb) return false;
    try {
      final allowed = await _channel.invokeMethod<bool>('isOsAudioAllowed');
      return allowed ?? true;
    } on PlatformException {
      return true;
    } on MissingPluginException {
      return true;
    }
  }

  Future<bool> play(AzadiSoundEffect effect) async {
    if (kIsWeb) return false;

    if (effect == AzadiSoundEffect.tap) {
      final now = DateTime.now();
      final last = _lastPlayAt[effect];
      if (last != null && now.difference(last) < _rapidTapAudioCooldown) {
        return false;
      }
      _lastPlayAt[effect] = now;
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final played = await _channel.invokeMethod<bool>(
          'playEffect',
          {'effectId': effect.channelId},
        );
        return played ?? false;
      } on PlatformException {
        return false;
      } on MissingPluginException {
        return false;
      }
    }

    if (defaultTargetPlatform == TargetPlatform.windows) {
      if (_windowsPlayInFlight.contains(effect)) {
        return false;
      }
      final allowed = await isOsAudioAllowed();
      if (!allowed) {
        return false;
      }
      return _playOnWindows(effect);
    }

    return false;
  }

  /// Pre-initializes the native Windows [AudioPlayer] and decodes the asset
  /// source ahead of the 1.7s Splash clock so audio playback causes zero stutter.
  Future<void> preloadEffect(AzadiSoundEffect effect) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return;
    }
    if (_windowsPlayers.containsKey(effect)) {
      return;
    }
    try {
      final player = _windowsPlayers.putIfAbsent(effect, () {
        final p = AudioPlayer();
        p.setReleaseMode(ReleaseMode.stop);
        return p;
      });
      await player
          .setSource(AssetSource(effect.windowsAssetPath))
          .timeout(const Duration(milliseconds: 700), onTimeout: () {});
    } on PlatformException {
      // Headless or restricted environment: fail cleanly without blocking UI.
    } on MissingPluginException {
      // Plugin absent in unit tests.
    } catch (_) {
      // Non-fatal audio preload failure must never block startup.
    }
  }

  Future<bool> _playOnWindows(AzadiSoundEffect effect) async {
    if (!_windowsPlayInFlight.add(effect)) {
      return false;
    }
    try {
      final player = _windowsPlayers.putIfAbsent(effect, () {
        final p = AudioPlayer();
        p.setReleaseMode(ReleaseMode.stop);
        return p;
      });
      await player
          .stop()
          .timeout(const Duration(milliseconds: 350), onTimeout: () {});
      await player
          .play(AssetSource(effect.windowsAssetPath))
          .timeout(const Duration(milliseconds: 500), onTimeout: () {});
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } finally {
      _windowsPlayInFlight.remove(effect);
    }
  }

  Future<void> dispose() async {
    for (final player in _windowsPlayers.values) {
      await player.dispose();
    }
    _windowsPlayers.clear();
  }
}

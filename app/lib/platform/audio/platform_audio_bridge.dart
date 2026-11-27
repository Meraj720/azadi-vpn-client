import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/audio/sound_effect.dart';

/// OS-specific audio implementation:
/// - Android: native Kotlin `SoundPool` (`res/raw/azadi_*.ogg`) with
///   `AUDIOFOCUS_NONE` and Silent/DND checks via `MethodChannel`.
/// - Windows: `audioplayers` low-latency WAV playback gated by native C++
///   Windows Focus Assist / Quiet Hours / Mute checks via `MethodChannel`.
class PlatformAudioBridge {
  PlatformAudioBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('me.azadivpn.app/audio');

  final MethodChannel _channel;
  final Map<AzadiSoundEffect, AudioPlayer> _windowsPlayers = {};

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
      final allowed = await isOsAudioAllowed();
      if (!allowed) {
        return false;
      }
      return _playOnWindows(effect);
    }

    return false;
  }

  Future<bool> _playOnWindows(AzadiSoundEffect effect) async {
    try {
      final player = _windowsPlayers.putIfAbsent(effect, () {
        final p = AudioPlayer();
        p.setReleaseMode(ReleaseMode.stop);
        return p;
      });
      await player.stop();
      await player.play(AssetSource(effect.windowsAssetPath));
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> dispose() async {
    for (final player in _windowsPlayers.values) {
      await player.dispose();
    }
    _windowsPlayers.clear();
  }
}

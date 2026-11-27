import '../constants/asset_paths.dart';

/// The 6 locked harmonic sound effects from `assets/azadi-sound-studio.html`
/// (Profile A: Turquoise Crystal).
enum AzadiSoundEffect {
  splash,
  connected,
  disconnected,
  error,
  notification,
  tap,
}

extension AzadiSoundEffectInfo on AzadiSoundEffect {
  String get channelId => switch (this) {
        AzadiSoundEffect.splash => 'splash',
        AzadiSoundEffect.connected => 'connected',
        AzadiSoundEffect.disconnected => 'disconnected',
        AzadiSoundEffect.error => 'error',
        AzadiSoundEffect.notification => 'notification',
        AzadiSoundEffect.tap => 'tap',
      };

  String get windowsAssetPath => switch (this) {
        AzadiSoundEffect.splash => AssetPaths.audioWavSplash,
        AzadiSoundEffect.connected => AssetPaths.audioWavConnected,
        AzadiSoundEffect.disconnected => AssetPaths.audioWavDisconnected,
        AzadiSoundEffect.error => AssetPaths.audioWavError,
        AzadiSoundEffect.notification => AssetPaths.audioWavNotification,
        AzadiSoundEffect.tap => AssetPaths.audioWavTap,
      };
}

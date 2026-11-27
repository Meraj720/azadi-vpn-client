/// Centralized registry of official vector, font, and audio asset paths.
///
/// Matches `docs/02-visual-identity.md` and `app/pubspec.yaml`.
abstract final class AssetPaths {
  // Brand & VPN State Icons (assets/icons/)
  static const String iconConnected = 'assets/icons/azadi-vpn-icon.svg';
  static const String iconIdle = 'assets/icons/azadi-icon-state-idle.svg';
  static const String iconConnecting = 'assets/icons/azadi-icon-state-connecting.svg';
  static const String iconError = 'assets/icons/azadi-icon-state-error.svg';
  static const String iconFavicon = 'assets/icons/azadi-favicon.svg';

  // Wordmarks (assets/wordmarks/)
  static const String wordmarkDark = 'assets/wordmarks/azadi-wordmark-dark.svg';
  static const String wordmarkLight = 'assets/wordmarks/azadi-wordmark-light.svg';

  // Lockups (assets/lockups/)
  static const String lockupHorizontalDark =
      'assets/lockups/azadi-lockup-horizontal-dark.svg';
  static const String lockupVerticalDark =
      'assets/lockups/azadi-lockup-vertical-dark.svg';

  // Windows Taskbar Tray Icons (assets/tray/)
  static const String trayDarkIdle = 'assets/tray/tray-idle.svg';
  static const String trayDarkConnecting = 'assets/tray/tray-connecting.svg';
  static const String trayDarkConnected = 'assets/tray/tray-connected.svg';
  static const String trayDarkError = 'assets/tray/tray-error.svg';
  static const String trayLightIdle = 'assets/tray/tray-light-idle.svg';
  static const String trayLightConnecting = 'assets/tray/tray-light-connecting.svg';
  static const String trayLightConnected = 'assets/tray/tray-light-connected.svg';
  static const String trayLightError = 'assets/tray/tray-light-error.svg';

  // Fonts
  static const String interVariableFont =
      'assets/fonts/inter/Inter-VariableFont_opsz,wght.ttf';
  static const String iranYekanPrefix = 'assets/fonts/iranyekan/';

  // Windows Audio Assets (relative path inside Flutter asset bundle for audioplayers AssetSource)
  static const String audioWavSplash = 'audio/wav/azadi-splash.wav';
  static const String audioWavConnected = 'audio/wav/azadi-connected.wav';
  static const String audioWavDisconnected = 'audio/wav/azadi-disconnected.wav';
  static const String audioWavError = 'audio/wav/azadi-error.wav';
  static const String audioWavNotification = 'audio/wav/azadi-notification.wav';
  static const String audioWavTap = 'audio/wav/azadi-tap.wav';
}

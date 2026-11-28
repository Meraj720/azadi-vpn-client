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

  // Rasterized PNG/ICO Windows Tray Icons rendered from assets/tray/*.svg
  static const String trayPngDarkIdle = 'assets/tray/png/tray_idle.png';
  static const String trayPngDarkConnecting =
      'assets/tray/png/tray_connecting.png';
  static const String trayPngDarkConnected =
      'assets/tray/png/tray_connected.png';
  static const String trayPngDarkError = 'assets/tray/png/tray_error.png';
  static const String trayPngLightIdle = 'assets/tray/png/tray_light_idle.png';
  static const String trayPngLightConnecting =
      'assets/tray/png/tray_light_connecting.png';
  static const String trayPngLightConnected =
      'assets/tray/png/tray_light_connected.png';
  static const String trayPngLightError =
      'assets/tray/png/tray_light_error.png';
  static const String trayIcoDarkIdle = 'assets/tray/ico/tray_idle.ico';
  static const String trayIcoDarkConnecting =
      'assets/tray/ico/tray_connecting.ico';
  static const String trayIcoDarkConnected =
      'assets/tray/ico/tray_connected.ico';
  static const String trayIcoDarkError = 'assets/tray/ico/tray_error.ico';
  static const String trayIcoLightIdle =
      'assets/tray/ico/tray_light_idle.ico';
  static const String trayIcoLightConnecting =
      'assets/tray/ico/tray_light_connecting.ico';
  static const String trayIcoLightConnected =
      'assets/tray/ico/tray_light_connected.ico';
  static const String trayIcoLightError =
      'assets/tray/ico/tray_light_error.ico';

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

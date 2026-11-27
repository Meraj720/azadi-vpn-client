import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Controls native desktop window sizing/framing transitions for the Windows
/// Splash Screen (`in-window-seamless` vs `floating-card`).
///
/// Safe no-op on non-Windows platforms and in headless tests when no native
/// window channel is registered.
class PlatformWindowBridge {
  static const MethodChannel _channel = MethodChannel('me.azadivpn.app/window');

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  Future<void> enterSplashFloatingCard() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('setSplashFloatingCard');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> enterMainWindow() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('setMainWindow');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }
}

final windowBridgeProvider = Provider<PlatformWindowBridge>((ref) {
  return PlatformWindowBridge();
});

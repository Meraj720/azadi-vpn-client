import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Controls native desktop window sizing/framing transitions, tray hide/restore,
/// live taskbar theme notifications (`SystemUsesLightTheme`), and Windows Startup
/// (`HKCU\...\Run`) via `me.azadivpn.app/window`.
///
/// Safe no-op on non-Windows platforms and in headless widget tests.
class PlatformWindowBridge {
  PlatformWindowBridge() {
    if (_isWindows) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  static const MethodChannel _channel = MethodChannel('me.azadivpn.app/window');

  final StreamController<bool> _taskbarLightController =
      StreamController<bool>.broadcast();

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  Stream<bool> get taskbarLightChanges => _taskbarLightController.stream;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onTaskbarThemeChanged') {
      final isLight = call.arguments == true;
      if (!_taskbarLightController.isClosed) {
        _taskbarLightController.add(isLight);
      }
    }
    return null;
  }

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

  Future<void> showWindow() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('showWindow');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> hideToTray() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('hideToTray');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> quitApp() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('quitApp');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<bool> isStartedMinimized() async {
    if (!_isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('isStartedMinimized') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> isTaskbarLightTheme() async {
    if (!_isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('isTaskbarLightTheme') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> getLaunchOnStartup() async {
    if (!_isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('getLaunchOnStartup') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> setLaunchOnStartup(bool enabled) async {
    if (!_isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'setLaunchOnStartup',
            <String, Object?>{'enabled': enabled},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  void dispose() {
    _taskbarLightController.close();
  }
}

final windowBridgeProvider = Provider<PlatformWindowBridge>((ref) {
  final bridge = PlatformWindowBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DesktopWindowSurfaceMode {
  mainWindow,
  splashFloatingCard,
  trayPopover,
}

/// Controls native desktop window sizing/framing transitions, tray hide/restore,
/// tray popover toggle, frameless dragging, taskbar theme notifications, and
/// Windows Startup (`HKCU\...\Run`) via `me.azadivpn.app/window`.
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
  final StreamController<DesktopWindowSurfaceMode> _windowModeController =
      StreamController<DesktopWindowSurfaceMode>.broadcast();
  final StreamController<bool> _maximizedController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _visibilityController =
      StreamController<bool>.broadcast();
  final StreamController<void> _systemShutdownController =
      StreamController<void>.broadcast();

  DesktopWindowSurfaceMode _currentSurfaceMode =
      DesktopWindowSurfaceMode.mainWindow;
  bool _isMaximized = false;
  bool _isWindowVisible = true;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  DesktopWindowSurfaceMode get currentSurfaceMode => _currentSurfaceMode;
  bool get isMaximized => _isMaximized;
  bool get isWindowVisible => _isWindowVisible;

  Stream<bool> get taskbarLightChanges => _taskbarLightController.stream;
  Stream<DesktopWindowSurfaceMode> get windowModeChanges =>
      _windowModeController.stream;
  Stream<bool> get maximizedChanges => _maximizedController.stream;
  Stream<bool> get windowVisibilityChanges => _visibilityController.stream;
  Stream<void> get systemShutdownEvents => _systemShutdownController.stream;

  void setWindowVisible(bool visible) {
    if (_isWindowVisible == visible) return;
    _isWindowVisible = visible;
    if (!_visibilityController.isClosed) {
      _visibilityController.add(visible);
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onTaskbarThemeChanged') {
      final isLight = call.arguments == true;
      if (!_taskbarLightController.isClosed) {
        _taskbarLightController.add(isLight);
      }
    } else if (call.method == 'onWindowModeChanged') {
      final mode = switch (call.arguments?.toString()) {
        'tray_popover' => DesktopWindowSurfaceMode.trayPopover,
        'splash_card' => DesktopWindowSurfaceMode.splashFloatingCard,
        _ => DesktopWindowSurfaceMode.mainWindow,
      };
      _currentSurfaceMode = mode;
      if (!_windowModeController.isClosed) {
        _windowModeController.add(mode);
      }
    } else if (call.method == 'onWindowMaximizedChanged') {
      final maximized = call.arguments == true;
      _isMaximized = maximized;
      if (!_maximizedController.isClosed) {
        _maximizedController.add(maximized);
      }
    } else if (call.method == 'onWindowVisibilityChanged') {
      setWindowVisible(call.arguments == true);
    } else if (call.method == 'onSystemShutdown') {
      if (!_systemShutdownController.isClosed) {
        _systemShutdownController.add(null);
      }
    }
    return null;
  }

  Future<bool> ensureWindowVisibleForSplash() async {
    if (!_isWindows) return true;
    try {
      return await _channel.invokeMethod<bool>('ensureWindowVisibleForSplash') ??
          true;
    } on MissingPluginException {
      return true;
    }
  }

  Future<bool> revealSplashWindow() async {
    setWindowVisible(true);
    if (!_isWindows) return true;
    try {
      return await _channel.invokeMethod<bool>('revealSplashWindow') ?? true;
    } on MissingPluginException {
      return true;
    }
  }

  Future<void> enterSplashFloatingCard() async {
    _currentSurfaceMode = DesktopWindowSurfaceMode.splashFloatingCard;
    if (!_windowModeController.isClosed) {
      _windowModeController.add(_currentSurfaceMode);
    }
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('setSplashFloatingCard');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> enterMainWindow() async {
    _currentSurfaceMode = DesktopWindowSurfaceMode.mainWindow;
    if (!_windowModeController.isClosed) {
      _windowModeController.add(_currentSurfaceMode);
    }
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('setMainWindow');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> enterTrayPopover() async {
    _currentSurfaceMode = DesktopWindowSurfaceMode.trayPopover;
    if (!_windowModeController.isClosed) {
      _windowModeController.add(_currentSurfaceMode);
    }
    setWindowVisible(true);
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('enterTrayPopover');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> toggleTrayPopover() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('toggleTrayPopover');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> showWindow() async {
    _currentSurfaceMode = DesktopWindowSurfaceMode.mainWindow;
    if (!_windowModeController.isClosed) {
      _windowModeController.add(_currentSurfaceMode);
    }
    setWindowVisible(true);
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('showWindow');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> startDragging() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('startDragging');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<void> minimizeWindow() async {
    setWindowVisible(false);
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('minimizeWindow');
    } on MissingPluginException {
      // Headless widget tests do not host the Win32 runner plugin.
    }
  }

  Future<bool> toggleMaximizeWindow() async {
    if (!_isWindows) return false;
    try {
      final res =
          await _channel.invokeMethod<bool>('toggleMaximizeWindow') ?? false;
      _isMaximized = res;
      if (!_maximizedController.isClosed) {
        _maximizedController.add(res);
      }
      return res;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> isWindowMaximized() async {
    if (!_isWindows) return false;
    try {
      final res =
          await _channel.invokeMethod<bool>('isWindowMaximized') ?? false;
      _isMaximized = res;
      return res;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> hideToTray() async {
    setWindowVisible(false);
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

  Future<void> notifyShutdownCleanupComplete() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('notifyShutdownCleanupComplete');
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

  Future<bool> setLaunchOnStartup(
    bool enabled, {
    bool silentInTray = true,
  }) async {
    if (!_isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'setLaunchOnStartup',
            <String, Object?>{
              'enabled': enabled,
              'silentInTray': silentInTray,
            },
          ) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  void dispose() {
    _taskbarLightController.close();
    _windowModeController.close();
    _maximizedController.close();
    _visibilityController.close();
    _systemShutdownController.close();
  }
}

class WindowVisibilityNotifier extends Notifier<bool> {
  @override
  bool build() {
    final bridge = ref.watch(windowBridgeProvider);
    final sub = bridge.windowVisibilityChanges.listen((visible) {
      if (state != visible) {
        state = visible;
      }
    });
    ref.onDispose(sub.cancel);
    return bridge.isWindowVisible;
  }
}

final windowBridgeProvider = Provider<PlatformWindowBridge>((ref) {
  final bridge = PlatformWindowBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});

final windowVisibilityProvider =
    NotifierProvider<WindowVisibilityNotifier, bool>(
  WindowVisibilityNotifier.new,
);

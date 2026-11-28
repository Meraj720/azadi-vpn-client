import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tray_manager/tray_manager.dart';

import '../../config/settings/app_settings.dart';
import '../../core/constants/asset_paths.dart';
import '../../core/vpn/vpn_state.dart';
import '../window/window_bridge.dart';

/// Resolves exact tray icon asset paths from the 8-icon `assets/tray/` matrix
/// matching Windows taskbar brightness (`SystemUsesLightTheme`) and VPN state.
abstract final class AzadiTrayVisuals {
  static String resolvePngAsset({
    required VpnConnectionStatus status,
    required bool isTaskbarLight,
  }) {
    if (isTaskbarLight) {
      return switch (status) {
        VpnConnectionStatus.idle => AssetPaths.trayPngLightIdle,
        VpnConnectionStatus.connecting => AssetPaths.trayPngLightConnecting,
        VpnConnectionStatus.connected => AssetPaths.trayPngLightConnected,
        VpnConnectionStatus.error => AssetPaths.trayPngLightError,
      };
    }
    return switch (status) {
      VpnConnectionStatus.idle => AssetPaths.trayPngDarkIdle,
      VpnConnectionStatus.connecting => AssetPaths.trayPngDarkConnecting,
      VpnConnectionStatus.connected => AssetPaths.trayPngDarkConnected,
      VpnConnectionStatus.error => AssetPaths.trayPngDarkError,
    };
  }

  static String resolveIcoAsset({
    required VpnConnectionStatus status,
    required bool isTaskbarLight,
  }) {
    if (isTaskbarLight) {
      return switch (status) {
        VpnConnectionStatus.idle => AssetPaths.trayIcoLightIdle,
        VpnConnectionStatus.connecting => AssetPaths.trayIcoLightConnecting,
        VpnConnectionStatus.connected => AssetPaths.trayIcoLightConnected,
        VpnConnectionStatus.error => AssetPaths.trayIcoLightError,
      };
    }
    return switch (status) {
      VpnConnectionStatus.idle => AssetPaths.trayIcoDarkIdle,
      VpnConnectionStatus.connecting => AssetPaths.trayIcoDarkConnecting,
      VpnConnectionStatus.connected => AssetPaths.trayIcoDarkConnected,
      VpnConnectionStatus.error => AssetPaths.trayIcoDarkError,
    };
  }
}

/// Manages the native 8-icon Windows System Tray (`tray_manager 0.9.1`), dynamic
/// taskbar theme updates (`WM_SETTINGCHANGE`), quick menu, and window restore.
class WindowsTrayService {
  WindowsTrayService({
    required this.windowBridge,
    required this.onPrimaryAction,
    required this.onSelectMode,
    required this.onQuitRequested,
    this.onToggleTrayPopover,
  });

  final PlatformWindowBridge windowBridge;
  final Future<void> Function() onPrimaryAction;
  final Future<void> Function(WindowsConnectionMode mode) onSelectMode;
  final Future<void> Function() onQuitRequested;
  final Future<void> Function()? onToggleTrayPopover;

  TrayIcon? _trayIcon;
  Menu? _menu;
  ListenerId? _trayListenerId;
  ListenerId? _menuListenerId;
  StreamSubscription<bool>? _taskbarThemeSub;

  VpnSessionState _lastVpnState = const VpnSessionState();
  AppSettings _lastSettings = const AppSettings();
  bool _isTaskbarLight = false;
  String? _currentIconAsset;

  int? _actionItemId;
  int? _modeTunItemId;
  int? _modeSystemProxyItemId;
  int? _modeLocalProxyItemId;
  int? _openItemId;
  int? _quitItemId;

  bool get isTaskbarLight => _isTaskbarLight;
  String? get currentIconAsset => _currentIconAsset;

  bool get _canRunNativeTray =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.windows &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> initialize({
    required VpnSessionState initialVpnState,
    required AppSettings initialSettings,
  }) async {
    _lastVpnState = initialVpnState;
    _lastSettings = initialSettings;
    _isTaskbarLight = await windowBridge.isTaskbarLightTheme();
    _taskbarThemeSub ??= windowBridge.taskbarLightChanges.listen((isLight) {
      unawaited(applyTaskbarLightTheme(isLight));
    });

    if (!_canRunNativeTray) {
      _currentIconAsset = AzadiTrayVisuals.resolvePngAsset(
        status: _lastVpnState.status,
        isTaskbarLight: _isTaskbarLight,
      );
      return;
    }

    _trayIcon ??= TrayIcon.create();
    final tray = _trayIcon;
    if (tray == null) return;

    tray.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
    _trayListenerId ??= tray.addListener((TrayIconEvent event) {
      if (event is TrayIconDoubleClickedEvent) {
        unawaited(windowBridge.showWindow());
      } else if (event is TrayIconClickedEvent) {
        final handler = onToggleTrayPopover;
        if (handler != null) {
          unawaited(handler());
        } else {
          unawaited(windowBridge.toggleTrayPopover());
        }
      }
    });

    await _applyVisualAndMenu();
    tray.setVisible(true);
  }

  Future<void> updateState({
    required VpnSessionState vpnState,
    required AppSettings settings,
  }) async {
    _lastVpnState = vpnState;
    _lastSettings = settings;
    await _applyVisualAndMenu();
  }

  Future<void> applyTaskbarLightTheme(bool isLight) async {
    _isTaskbarLight = isLight;
    await _applyVisualAndMenu();
  }

  Future<void> _applyVisualAndMenu() async {
    final assetPath = AzadiTrayVisuals.resolvePngAsset(
      status: _lastVpnState.status,
      isTaskbarLight: _isTaskbarLight,
    );
    _currentIconAsset = assetPath;

    final tray = _trayIcon;
    if (tray == null || !_canRunNativeTray) return;

    final image = ImageAsset.fromAsset(assetPath);
    if (image != null) {
      tray.icon = image;
    }

    final isFa = _lastSettings.isPersian;
    tray.setTooltip(_buildTooltip(isFa));
    _rebuildMenu(tray, isFa);
  }

  String _buildTooltip(bool isFa) {
    final transport = _lastVpnState.activeTransport;
    return switch (_lastVpnState.status) {
      VpnConnectionStatus.idle =>
        isFa ? 'Azadi VPN — غیرمتصل' : 'Azadi VPN — Disconnected',
      VpnConnectionStatus.connecting =>
        isFa ? 'Azadi VPN — در حال اتصال...' : 'Azadi VPN — Connecting...',
      VpnConnectionStatus.connected => transport != null
          ? 'Azadi VPN — $transport'
          : (isFa ? 'Azadi VPN — متصل' : 'Azadi VPN — Connected'),
      VpnConnectionStatus.error =>
        isFa ? 'Azadi VPN — خطا در اتصال' : 'Azadi VPN — Connection Error',
    };
  }

  void _rebuildMenu(TrayIcon tray, bool isFa) {
    if (_menuListenerId != null && _menu != null) {
      _menu!.removeListener(_menuListenerId!);
      _menuListenerId = null;
    }
    _menu?.dispose();

    final menu = Menu.create();
    if (menu == null) return;

    final headerItem = MenuItem.createWithLabelAndType(
      _buildTooltip(isFa),
      MenuItemType.normal,
    );
    if (headerItem != null) {
      headerItem.isEnabled = false;
      menu.addItem(headerItem);
    }

    menu.addSeparator();

    final actionLabel = switch (_lastVpnState.status) {
      VpnConnectionStatus.idle ||
      VpnConnectionStatus.error =>
        isFa ? 'اتصال به Azadi VPN' : 'Connect',
      VpnConnectionStatus.connecting => isFa ? 'لغو اتصال' : 'Cancel Connect',
      VpnConnectionStatus.connected => isFa ? 'قطع اتصال' : 'Disconnect',
    };
    final actionItem =
        MenuItem.createWithLabelAndType(actionLabel, MenuItemType.normal);
    if (actionItem != null) {
      _actionItemId = actionItem.id;
      menu.addItem(actionItem);
    }

    final modeSubmenu = Menu.create();
    final modeParent = MenuItem.createWithLabelAndType(
      isFa ? 'حالت اتصال' : 'Connection Mode',
      MenuItemType.submenu,
    );
    if (modeSubmenu != null && modeParent != null) {
      final cur = _lastSettings.windowsConnectionMode;

      final tunItem = MenuItem.createWithLabelAndType(
        isFa ? 'TUN سیستمی (پیش‌فرض)' : 'TUN (Recommended)',
        MenuItemType.radio,
      );
      if (tunItem != null) {
        tunItem.radioGroup = 1;
        tunItem.state = cur == WindowsConnectionMode.tun
            ? MenuItemState.checked
            : MenuItemState.unchecked;
        _modeTunItemId = tunItem.id;
        modeSubmenu.addItem(tunItem);
      }

      final sysProxyItem = MenuItem.createWithLabelAndType(
        isFa ? 'System Proxy (بدون ادمین)' : 'System Proxy (No Admin)',
        MenuItemType.radio,
      );
      if (sysProxyItem != null) {
        sysProxyItem.radioGroup = 1;
        sysProxyItem.state = cur == WindowsConnectionMode.systemProxy
            ? MenuItemState.checked
            : MenuItemState.unchecked;
        _modeSystemProxyItemId = sysProxyItem.id;
        modeSubmenu.addItem(sysProxyItem);
      }

      final localProxyItem = MenuItem.createWithLabelAndType(
        isFa ? 'Local Proxy (127.0.0.1:10808)' : 'Local Proxy (127.0.0.1:10808)',
        MenuItemType.radio,
      );
      if (localProxyItem != null) {
        localProxyItem.radioGroup = 1;
        localProxyItem.state = cur == WindowsConnectionMode.localProxy
            ? MenuItemState.checked
            : MenuItemState.unchecked;
        _modeLocalProxyItemId = localProxyItem.id;
        modeSubmenu.addItem(localProxyItem);
      }

      modeParent.submenu = modeSubmenu;
      menu.addItem(modeParent);
    }

    menu.addSeparator();

    final openItem = MenuItem.createWithLabelAndType(
      isFa ? 'نمایش پنجره Azadi VPN' : 'Open Azadi VPN',
      MenuItemType.normal,
    );
    if (openItem != null) {
      _openItemId = openItem.id;
      menu.addItem(openItem);
    }

    final quitItem = MenuItem.createWithLabelAndType(
      isFa ? 'خروج کامل' : 'Quit Azadi VPN',
      MenuItemType.normal,
    );
    if (quitItem != null) {
      _quitItemId = quitItem.id;
      menu.addItem(quitItem);
    }

    _menuListenerId = menu.addListener((MenuEvent event) {
      if (event is! MenuItemClickedEvent) return;
      final id = event.itemId;
      if (id == _actionItemId) {
        unawaited(onPrimaryAction());
      } else if (id == _modeTunItemId) {
        unawaited(onSelectMode(WindowsConnectionMode.tun));
      } else if (id == _modeSystemProxyItemId) {
        unawaited(onSelectMode(WindowsConnectionMode.systemProxy));
      } else if (id == _modeLocalProxyItemId) {
        unawaited(onSelectMode(WindowsConnectionMode.localProxy));
      } else if (id == _openItemId) {
        unawaited(windowBridge.showWindow());
      } else if (id == _quitItemId) {
        unawaited(onQuitRequested());
      }
    });

    _menu = menu;
    tray.setContextMenu(menu);
  }

  Future<void> dispose() async {
    await _taskbarThemeSub?.cancel();
    _taskbarThemeSub = null;
    if (_trayListenerId != null && _trayIcon != null) {
      _trayIcon!.removeListener(_trayListenerId!);
      _trayListenerId = null;
    }
    if (_menuListenerId != null && _menu != null) {
      _menu!.removeListener(_menuListenerId!);
      _menuListenerId = null;
    }
    _menu?.dispose();
    _menu = null;
    _trayIcon?.dispose();
    _trayIcon = null;
  }
}

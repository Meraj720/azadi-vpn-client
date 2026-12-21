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
  final List<Menu> _retainedMenus = <Menu>[];
  final List<MenuItem> _retainedItems = <MenuItem>[];
  final List<(MenuItem, ListenerId)> _retainedItemListeners =
      <(MenuItem, ListenerId)>[];
  ListenerId? _trayListenerId;
  StreamSubscription<bool>? _taskbarThemeSub;

  VpnSessionState _lastVpnState = const VpnSessionState();
  AppSettings _lastSettings = const AppSettings();
  bool _isTaskbarLight = false;
  String? _currentIconAsset;
  String? _lastAppliedSignature;
  Timer? _coalesceTimer;
  bool _disposed = false;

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
    if (!_canRunNativeTray) {
      await _applyVisualAndMenu();
      return;
    }
    _scheduleApplyVisualAndMenu();
  }

  Future<void> applyTaskbarLightTheme(bool isLight) async {
    _isTaskbarLight = isLight;
    if (!_canRunNativeTray) {
      await _applyVisualAndMenu();
      return;
    }
    _scheduleApplyVisualAndMenu();
  }

  void _scheduleApplyVisualAndMenu() {
    if (_disposed) return;
    _coalesceTimer?.cancel();
    _coalesceTimer = Timer(const Duration(milliseconds: 90), () {
      _coalesceTimer = null;
      if (!_disposed) {
        unawaited(_applyVisualAndMenu());
      }
    });
  }

  Future<void> _applyVisualAndMenu() async {
    if (_disposed) return;
    final assetPath = AzadiTrayVisuals.resolvePngAsset(
      status: _lastVpnState.status,
      isTaskbarLight: _isTaskbarLight,
    );
    _currentIconAsset = assetPath;

    final tray = _trayIcon;
    if (tray == null || !_canRunNativeTray) return;

    final isFa = _lastSettings.isPersian;
    final tooltip = _buildTooltip(isFa);
    final signature =
        '$assetPath|$tooltip|${_lastVpnState.status.name}|${_lastSettings.windowsConnectionMode.name}|$isFa';
    if (signature == _lastAppliedSignature) {
      return;
    }
    _lastAppliedSignature = signature;

    final image = ImageAsset.fromAsset(assetPath);
    if (image != null) {
      tray.icon = image;
    }

    tray.setTooltip(tooltip);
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

  void _bindItemClick(MenuItem item, FutureOr<void> Function() action) {
    final lid = item.addListener((MenuEvent event) {
      if (event is! MenuItemClickedEvent) return;
      // Defer outside cnativeapi's synchronous MenuItem callback so Win32
      // TrackPopupMenu unwinds before mutating state or tearing down tray/app.
      Timer.run(() {
        unawaited(Future<void>.sync(action));
      });
    });
    _retainedItemListeners.add((item, lid));
  }

  void _disposeRetainedMenus({
    required Menu? oldMenu,
    required List<Menu> oldMenus,
    required List<MenuItem> oldItems,
    required List<(MenuItem, ListenerId)> oldListeners,
  }) {
    for (final (item, lid) in oldListeners) {
      try {
        item.removeListener(lid);
      } on Object {
        // Ignore listener removal errors during rebuild/teardown.
      }
    }
    for (final item in oldItems) {
      try {
        item.dispose();
      } on Object {
        // Ignore native MenuItem dispose error during rebuild/teardown.
      }
    }
    for (final sub in oldMenus) {
      try {
        sub.dispose();
      } on Object {
        // Ignore native submenu dispose error during rebuild/teardown.
      }
    }
    try {
      oldMenu?.dispose();
    } on Object {
      // Ignore native menu dispose error during rebuild/teardown.
    }
  }

  void _rebuildMenu(TrayIcon tray, bool isFa) {
    final prevMenu = _menu;
    final prevMenus = List<Menu>.from(_retainedMenus);
    final prevItems = List<MenuItem>.from(_retainedItems);
    final prevListeners = List<(MenuItem, ListenerId)>.from(_retainedItemListeners);
    _menu = null;
    _retainedMenus.clear();
    _retainedItems.clear();
    _retainedItemListeners.clear();

    final menu = Menu.create();
    if (menu == null) {
      _disposeRetainedMenus(
        oldMenu: prevMenu,
        oldMenus: prevMenus,
        oldItems: prevItems,
        oldListeners: prevListeners,
      );
      return;
    }

    final headerItem = MenuItem.createWithLabelAndType(
      _buildTooltip(isFa),
      MenuItemType.normal,
    );
    if (headerItem != null) {
      headerItem.isEnabled = false;
      _retainedItems.add(headerItem);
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
      _retainedItems.add(actionItem);
      _bindItemClick(actionItem, onPrimaryAction);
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
        _retainedItems.add(tunItem);
        _bindItemClick(tunItem, () => onSelectMode(WindowsConnectionMode.tun));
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
        _retainedItems.add(sysProxyItem);
        _bindItemClick(
          sysProxyItem,
          () => onSelectMode(WindowsConnectionMode.systemProxy),
        );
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
        _retainedItems.add(localProxyItem);
        _bindItemClick(
          localProxyItem,
          () => onSelectMode(WindowsConnectionMode.localProxy),
        );
        modeSubmenu.addItem(localProxyItem);
      }

      modeParent.submenu = modeSubmenu;
      _retainedMenus.add(modeSubmenu);
      _retainedItems.add(modeParent);
      menu.addItem(modeParent);
    }

    menu.addSeparator();

    final openItem = MenuItem.createWithLabelAndType(
      isFa ? 'نمایش پنجره Azadi VPN' : 'Open Azadi VPN',
      MenuItemType.normal,
    );
    if (openItem != null) {
      _retainedItems.add(openItem);
      _bindItemClick(openItem, windowBridge.showWindow);
      menu.addItem(openItem);
    }

    final quitItem = MenuItem.createWithLabelAndType(
      isFa ? 'خروج کامل' : 'Quit Azadi VPN',
      MenuItemType.normal,
    );
    if (quitItem != null) {
      _retainedItems.add(quitItem);
      _bindItemClick(quitItem, onQuitRequested);
      menu.addItem(quitItem);
    }

    _menu = menu;
    tray.setContextMenu(menu);

    // Dispose the previous menu objects after the active native menu callback unwinds.
    Timer.run(() {
      _disposeRetainedMenus(
        oldMenu: prevMenu,
        oldMenus: prevMenus,
        oldItems: prevItems,
        oldListeners: prevListeners,
      );
    });
  }

  Future<void> dispose() async {
    _disposed = true;
    _coalesceTimer?.cancel();
    _coalesceTimer = null;
    try {
      await _taskbarThemeSub?.cancel();
    } on Object {
      // Ignore stream cancellation error during shutdown.
    }
    _taskbarThemeSub = null;
    try {
      _trayIcon?.setVisible(false);
    } on Object {
      // Ignore native tray visibility teardown errors.
    }
    try {
      if (_trayListenerId != null && _trayIcon != null) {
        _trayIcon!.removeListener(_trayListenerId!);
      }
    } on Object {
      // Ignore listener removal errors on exit.
    }
    _trayListenerId = null;

    final prevMenu = _menu;
    final prevMenus = List<Menu>.from(_retainedMenus);
    final prevItems = List<MenuItem>.from(_retainedItems);
    final prevListeners =
        List<(MenuItem, ListenerId)>.from(_retainedItemListeners);
    _menu = null;
    _retainedMenus.clear();
    _retainedItems.clear();
    _retainedItemListeners.clear();
    _disposeRetainedMenus(
      oldMenu: prevMenu,
      oldMenus: prevMenus,
      oldItems: prevItems,
      oldListeners: prevListeners,
    );

    try {
      _trayIcon?.dispose();
    } on Object {
      // Ignore native tray icon dispose error on exit.
    }
    _trayIcon = null;
  }
}

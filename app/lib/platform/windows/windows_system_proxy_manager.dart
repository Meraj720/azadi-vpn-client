import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:win32/win32.dart';

/// Reads, snapshots, and restores Windows per-user WinINET proxy settings
/// (`HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`) so a
/// crash or hard force-kill never leaves the user with a broken dead proxy.
class WindowsSystemProxyManager {
  WindowsSystemProxyManager({
    this.supportDirProvider,
  });

  final Future<Directory> Function()? supportDirProvider;

  static const String _internetSettingsSubKey =
      r'Software\Microsoft\Windows\CurrentVersion\Internet Settings';
  static const int _internetOptionRefresh = 37;
  static const int _internetOptionSettingsChanged = 39;

  static final DynamicLibrary? _wininet =
      !kIsWeb && Platform.isWindows ? DynamicLibrary.open('wininet.dll') : null;
  static final int Function(Pointer<Void>, int, Pointer<Void>, int)?
      _internetSetOptionW = _wininet?.lookupFunction<
          Int32 Function(Pointer<Void>, Uint32, Pointer<Void>, Uint32),
          int Function(Pointer<Void>, int, Pointer<Void>, int)>(
        'InternetSetOptionW',
      );

  Future<File> _backupFile() async {
    final dir = supportDirProvider != null
        ? await supportDirProvider!()
        : await getApplicationSupportDirectory();
    final azadiDir = Directory('${dir.path}${Platform.pathSeparator}AzadiVPN')
      ..createSync(recursive: true);
    return File('${azadiDir.path}${Platform.pathSeparator}proxy_backup.json');
  }

  /// Captures the user's pre-Azadi system proxy values if no crash-recovery
  /// backup already exists on disk.
  Future<void> captureBackupIfNeeded() async {
    if (kIsWeb || !Platform.isWindows) return;
    final file = await _backupFile();
    if (file.existsSync()) return;

    final snapshot = readCurrentSystemProxy();
    await file.writeAsString(jsonEncode(snapshot), flush: true);
  }

  /// Reads current WinINET proxy registry values.
  Map<String, Object?> readCurrentSystemProxy() {
    if (kIsWeb || !Platform.isWindows) {
      return const <String, Object?>{'proxyEnable': 0};
    }

    return using((arena) {
      final hKeyPtr = arena<Pointer>();
      final subKey = _internetSettingsSubKey.toPcwstr(allocator: arena);
      final openErr = RegOpenKeyEx(
        HKEY_CURRENT_USER,
        subKey,
        0,
        KEY_READ,
        hKeyPtr,
      );
      if (openErr.isError) {
        return const <String, Object?>{'proxyEnable': 0};
      }

      final hKey = HKEY(hKeyPtr.value);
      try {
        final proxyEnable = _readDword(hKey, 'ProxyEnable', arena) ?? 0;
        final proxyServer = _readString(hKey, 'ProxyServer', arena);
        final proxyOverride = _readString(hKey, 'ProxyOverride', arena);
        final autoConfigUrl = _readString(hKey, 'AutoConfigURL', arena);
        return <String, Object?>{
          'proxyEnable': proxyEnable,
          'proxyServer': proxyServer,
          'proxyOverride': proxyOverride,
          'autoConfigUrl': autoConfigUrl,
        };
      } finally {
        RegCloseKey(hKey);
      }
    });
  }

  /// Applies Windows WinINET system proxy pointing to `127.0.0.1:<port>`
  /// and broadcasts live browser/OS refresh.
  Future<void> applySystemProxy({
    required int port,
    String bypassList =
        'localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;192.168.*;*.local;<local>',
  }) async {
    if (kIsWeb || !Platform.isWindows) return;
    await captureBackupIfNeeded();

    using((arena) {
      final hKeyPtr = arena<Pointer>();
      final subKey = _internetSettingsSubKey.toPcwstr(allocator: arena);
      final openErr = RegOpenKeyEx(
        HKEY_CURRENT_USER,
        subKey,
        0,
        KEY_READ | KEY_SET_VALUE,
        hKeyPtr,
      );
      if (openErr.isError) return;

      final hKey = HKEY(hKeyPtr.value);
      try {
        _writeDword(hKey, 'ProxyEnable', 1, arena);
        _writeString(hKey, 'ProxyServer', '127.0.0.1:$port', arena);
        _writeString(hKey, 'ProxyOverride', bypassList, arena);
        RegDeleteValue(hKey, 'AutoConfigURL'.toPcwstr(allocator: arena));
      } finally {
        RegCloseKey(hKey);
      }
    });
    await notifySystemProxyChangedAsync();
  }

  /// Restores any pre-existing proxy snapshot saved before Azadi connected
  /// (used both on normal disconnect and crash recovery at cold app launch).
  Future<bool> restoreBackupIfPresent() async {
    if (kIsWeb || !Platform.isWindows) return false;
    final file = await _backupFile();
    if (!file.existsSync()) return false;

    Map<String, Object?> snapshot;
    try {
      final decoded = jsonDecode(await file.readAsString());
      snapshot = decoded is Map<String, Object?>
          ? decoded
          : const <String, Object?>{'proxyEnable': 0};
    } on Object {
      snapshot = const <String, Object?>{'proxyEnable': 0};
    }

    using((arena) {
      final hKeyPtr = arena<Pointer>();
      final subKey = _internetSettingsSubKey.toPcwstr(allocator: arena);
      final openErr = RegOpenKeyEx(
        HKEY_CURRENT_USER,
        subKey,
        0,
        KEY_READ | KEY_SET_VALUE,
        hKeyPtr,
      );
      if (openErr.isError) return;

      final hKey = HKEY(hKeyPtr.value);
      try {
        final enable = (snapshot['proxyEnable'] as num?)?.toInt() ?? 0;
        _writeDword(hKey, 'ProxyEnable', enable, arena);

        _restoreOrDeleteString(
          hKey,
          'ProxyServer',
          snapshot['proxyServer'] as String?,
          arena,
        );
        _restoreOrDeleteString(
          hKey,
          'ProxyOverride',
          snapshot['proxyOverride'] as String?,
          arena,
        );
        _restoreOrDeleteString(
          hKey,
          'AutoConfigURL',
          snapshot['autoConfigUrl'] as String?,
          arena,
        );
      } finally {
        RegCloseKey(hKey);
      }
    });

    await notifySystemProxyChangedAsync();
    try {
      await file.delete();
    } on Object {
      // Ignore cleanup race if file was already removed.
    }
    return true;
  }

  /// Ensures any stale Azadi loopback proxy left after `sing-box` exit or crash
  /// is cleaned up even if `proxy_backup.json` was missing, and refreshes WinINET
  /// only when the registry actually changed.
  Future<void> clearStaleAzadiProxyIfMatching({required int port}) async {
    if (kIsWeb || !Platform.isWindows) return;
    final restored = await restoreBackupIfPresent();
    if (restored) return;

    final current = readCurrentSystemProxy();
    final enabled = (current['proxyEnable'] as num?)?.toInt() ?? 0;
    final server = (current['proxyServer'] as String?)?.trim() ?? '';
    if (enabled == 1 && server == '127.0.0.1:$port') {
      using((arena) {
        final hKeyPtr = arena<Pointer>();
        final subKey = _internetSettingsSubKey.toPcwstr(allocator: arena);
        final openErr = RegOpenKeyEx(
          HKEY_CURRENT_USER,
          subKey,
          0,
          KEY_READ | KEY_SET_VALUE,
          hKeyPtr,
        );
        if (openErr.isError) return;
        final hKey = HKEY(hKeyPtr.value);
        try {
          _writeDword(hKey, 'ProxyEnable', 0, arena);
          RegDeleteValue(hKey, 'ProxyServer'.toPcwstr(allocator: arena));
          RegDeleteValue(hKey, 'ProxyOverride'.toPcwstr(allocator: arena));
        } finally {
          RegCloseKey(hKey);
        }
      });
      await notifySystemProxyChangedAsync();
    }
  }

  /// Runs `InternetSetOptionW` off the Flutter UI thread so synchronous Win32
  /// `WM_SETTINGCHANGE` broadcasts never stall the UI message loop.
  Future<void> notifySystemProxyChangedAsync() async {
    if (kIsWeb || !Platform.isWindows) return;
    await Isolate.run(_notifySystemProxyChangedSync);
  }

  /// Synchronous WinINET refresh helper (prefer [notifySystemProxyChangedAsync]
  /// on UI paths).
  void notifySystemProxyChanged() {
    if (kIsWeb || !Platform.isWindows) return;
    _notifySystemProxyChangedSync();
  }

  static void _notifySystemProxyChangedSync() {
    final fn = _internetSetOptionW;
    if (fn == null) return;
    fn(nullptr, _internetOptionSettingsChanged, nullptr, 0);
    fn(nullptr, _internetOptionRefresh, nullptr, 0);
  }

  int? _readDword(HKEY hKey, String valueName, Arena arena) {
    final typePtr = arena<Uint32>();
    final dataPtr = arena<Uint32>();
    final sizePtr = arena<Uint32>()..value = 4;
    final err = RegQueryValueEx(
      hKey,
      valueName.toPcwstr(allocator: arena),
      typePtr,
      dataPtr.cast<Uint8>(),
      sizePtr,
    );
    if (err.isError || typePtr.value != REG_DWORD) {
      return null;
    }
    return dataPtr.value;
  }

  String? _readString(HKEY hKey, String valueName, Arena arena) {
    final namePtr = valueName.toPcwstr(allocator: arena);
    final typePtr = arena<Uint32>();
    final sizePtr = arena<Uint32>();
    final probeErr = RegQueryValueEx(hKey, namePtr, typePtr, null, sizePtr);
    if (probeErr.isError || sizePtr.value == 0) {
      return null;
    }

    final byteCount = sizePtr.value;
    final buf = arena<Uint8>(byteCount);
    final readErr = RegQueryValueEx(hKey, namePtr, typePtr, buf, sizePtr);
    if (readErr.isError) return null;
    if (typePtr.value != REG_SZ && typePtr.value != REG_EXPAND_SZ) return null;
    return PCWSTR(buf.cast<Utf16>()).toDartString();
  }

  void _writeDword(HKEY hKey, String valueName, int value, Arena arena) {
    final dataPtr = arena<Uint32>()..value = value;
    RegSetValueEx(
      hKey,
      valueName.toPcwstr(allocator: arena),
      REG_DWORD,
      dataPtr.cast<Uint8>(),
      4,
    );
  }

  void _writeString(HKEY hKey, String valueName, String value, Arena arena) {
    final pcwstr = value.toPcwstr(allocator: arena);
    final byteLen = (value.length + 1) * 2;
    RegSetValueEx(
      hKey,
      valueName.toPcwstr(allocator: arena),
      REG_SZ,
      pcwstr.cast<Uint8>(),
      byteLen,
    );
  }

  void _restoreOrDeleteString(
    HKEY hKey,
    String valueName,
    String? previous,
    Arena arena,
  ) {
    if (previous == null) {
      RegDeleteValue(hKey, valueName.toPcwstr(allocator: arena));
    } else {
      _writeString(hKey, valueName, previous, arena);
    }
  }
}

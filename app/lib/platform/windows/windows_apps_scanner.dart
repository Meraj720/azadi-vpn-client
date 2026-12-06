import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:win32/win32.dart';

import '../../core/vpn/vpn_routing_options.dart';

/// Discovered Windows user executable for Split Tunneling selection.
class WindowsInstalledApp {
  const WindowsInstalledApp({
    required this.exeName,
    required this.displayName,
    this.isRunning = false,
  });

  final String exeName;
  final String displayName;
  final bool isRunning;
}

/// Scans live running user processes and common Windows app folders without
/// elevated privileges or blocking the UI isolate, and provides a native `.exe`
/// file chooser for manual Split Tunneling additions.
class WindowsAppsScanner {
  const WindowsAppsScanner();

  static const Set<String> _ignoredSystemImages = <String>{
    'svchost.exe',
    'csrss.exe',
    'dwm.exe',
    'conhost.exe',
    'smss.exe',
    'wininit.exe',
    'winlogon.exe',
    'services.exe',
    'lsass.exe',
    'spoolsv.exe',
    'fontdrvhost.exe',
    'sihost.exe',
    'taskhostw.exe',
    'runtimebroker.exe',
    'ctfmon.exe',
    'dllhost.exe',
    'audiodg.exe',
    'searchhost.exe',
    'searchindexer.exe',
    'startmenuexperiencehost.exe',
    'shellexperiencehost.exe',
    'textinputhost.exe',
    'applicationframehost.exe',
    'wudfhost.exe',
    'securityhealthservice.exe',
    'securityhealthsystray.exe',
    'msmpeng.exe',
    'nissrv.exe',
    'dashost.exe',
    'backgroundtaskhost.exe',
    'systemsettings.exe',
    'widgetservice.exe',
    'widgets.exe',
    'aether.exe',
    'azadivpnservice.exe',
    'sing-box.exe',
    'azadi_vpn.exe',
  };

  static const Map<String, String> _knownFriendlyNames = <String, String>{
    'chrome.exe': 'Google Chrome',
    'msedge.exe': 'Microsoft Edge',
    'firefox.exe': 'Mozilla Firefox',
    'brave.exe': 'Brave Browser',
    'opera.exe': 'Opera',
    'vivaldi.exe': 'Vivaldi',
    'telegram.exe': 'Telegram Desktop',
    'discord.exe': 'Discord',
    'whatsapp.exe': 'WhatsApp',
    'code.exe': 'Visual Studio Code',
    'spotify.exe': 'Spotify',
    'steam.exe': 'Steam',
    'vlc.exe': 'VLC Media Player',
    'obs64.exe': 'OBS Studio',
    'zoom.exe': 'Zoom',
    'slack.exe': 'Slack',
    'notion.exe': 'Notion',
    'postman.exe': 'Postman',
    'cursor.exe': 'Cursor',
    'outlook.exe': 'Microsoft Outlook',
    'winscp.exe': 'WinSCP',
    'filezilla.exe': 'FileZilla',
  };

  Future<List<WindowsInstalledApp>> scanInstalledAndRunningApps() async {
    if (kIsWeb || !Platform.isWindows) {
      return const <WindowsInstalledApp>[];
    }
    return Isolate.run(_scanSync);
  }

  /// Opens the native Windows file chooser filtered to `.exe` files and
  /// returns the validated executable filename (never the full directory path
  /// in Split Tunneling rules), or `null` if cancelled.
  Future<String?> pickExecutableName({
    String title = 'Select Application (.exe)',
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      return null;
    }
    return Isolate.run(() => _openExeDialogSync(title));
  }

  static List<WindowsInstalledApp> _scanSync() {
    final running = <String, String>{};
    try {
      final res = Process.runSync(
        'tasklist',
        const <String>['/FO', 'CSV', '/NH'],
        runInShell: false,
      );
      if (res.exitCode == 0) {
        final lines = (res.stdout as String? ?? '').split(RegExp(r'\r?\n'));
        for (final line in lines) {
          final match = RegExp(r'^"([^"]+)"').firstMatch(line.trim());
          if (match == null) continue;
          final rawName = match.group(1) ?? '';
          final clean = VpnOptionValidators.normalizeProcessName(rawName);
          if (clean == null) continue;
          final lower = clean.toLowerCase();
          if (_ignoredSystemImages.contains(lower)) continue;
          running.putIfAbsent(lower, () => clean);
        }
      }
    } on Object {
      // Best-effort process inspection; continue with folder scan.
    }

    final installed = <String, String>{};
    final roots = <String>[
      if (Platform.environment['LOCALAPPDATA'] case final localApp?
          when localApp.isNotEmpty)
        '$localApp\\Programs',
      if (Platform.environment['ProgramFiles'] case final pf?
          when pf.isNotEmpty)
        pf,
      if (Platform.environment['ProgramFiles(x86)'] case final pf86?
          when pf86.isNotEmpty)
        pf86,
    ];

    for (final root in roots) {
      _scanDirectoryForExes(
        Directory(root),
        depth: 0,
        maxDepth: 2,
        outByLower: installed,
        maxItems: 140,
      );
      if (installed.length >= 140) break;
    }

    final merged = <String, WindowsInstalledApp>{};
    for (final entry in running.entries) {
      merged[entry.key] = WindowsInstalledApp(
        exeName: entry.value,
        displayName: _friendlyNameFor(entry.value),
        isRunning: true,
      );
    }
    for (final entry in installed.entries) {
      merged.putIfAbsent(
        entry.key,
        () => WindowsInstalledApp(
          exeName: entry.value,
          displayName: _friendlyNameFor(entry.value),
          isRunning: false,
        ),
      );
    }

    final list = merged.values.toList(growable: false);
    list.sort((a, b) {
      if (a.isRunning != b.isRunning) {
        return a.isRunning ? -1 : 1;
      }
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  static void _scanDirectoryForExes(
    Directory dir, {
    required int depth,
    required int maxDepth,
    required Map<String, String> outByLower,
    required int maxItems,
  }) {
    if (outByLower.length >= maxItems) return;
    try {
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync(followLinks: false)) {
        if (outByLower.length >= maxItems) break;
        if (entity is File) {
          final sep = entity.path.lastIndexOf(Platform.pathSeparator);
          final fileName =
              sep >= 0 ? entity.path.substring(sep + 1) : entity.path;
          final lower = fileName.toLowerCase();
          if (!lower.endsWith('.exe')) continue;
          if (_ignoredSystemImages.contains(lower) ||
              lower.contains('unins') ||
              lower.contains('setup') ||
              lower.contains('update') ||
              lower.contains('crashpad') ||
              lower.contains('helper')) {
            continue;
          }
          final clean = VpnOptionValidators.normalizeProcessName(fileName);
          if (clean != null) {
            outByLower.putIfAbsent(clean.toLowerCase(), () => clean);
          }
        } else if (entity is Directory && depth < maxDepth) {
          _scanDirectoryForExes(
            entity,
            depth: depth + 1,
            maxDepth: maxDepth,
            outByLower: outByLower,
            maxItems: maxItems,
          );
        }
      }
    } on Object {
      // Skip protected or inaccessible system subdirectories cleanly.
    }
  }

  static String _friendlyNameFor(String exeName) {
    final lower = exeName.toLowerCase();
    final known = _knownFriendlyNames[lower];
    if (known != null) return known;
    final stem =
        lower.endsWith('.exe') ? exeName.substring(0, exeName.length - 4) : exeName;
    if (stem.isEmpty) return exeName;
    return stem[0].toUpperCase() + stem.substring(1);
  }

  static String? _openExeDialogSync(String title) {
    final arena = Arena();
    try {
      const maxPathChars = 512;
      final fileBuf = arena<Uint16>(maxPathChars);
      for (var i = 0; i < maxPathChars; i++) {
        fileBuf[i] = 0;
      }
      final filterUnits = 'Executables (*.exe)\u0000*.exe\u0000\u0000'.codeUnits;
      final filterPtr = arena<Uint16>(filterUnits.length);
      for (var i = 0; i < filterUnits.length; i++) {
        filterPtr[i] = filterUnits[i];
      }
      final titlePtr = title.toNativeUtf16(allocator: arena);
      final ofn = arena<OPENFILENAME>();
      ofn.ref
        ..lStructSize = sizeOf<OPENFILENAME>()
        ..hwndOwner = GetForegroundWindow()
        ..lpstrFilter = PWSTR(filterPtr.cast<Utf16>())
        ..nFilterIndex = 1
        ..lpstrFile = PWSTR(fileBuf.cast<Utf16>())
        ..nMaxFile = maxPathChars
        ..lpstrTitle = PWSTR(titlePtr)
        ..Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;

      final ok = GetOpenFileName(ofn);
      if (!ok) return null;
      final selectedPath = fileBuf.cast<Utf16>().toDartString();
      final sep = selectedPath.lastIndexOf(RegExp(r'[\\/]'));
      final fileName =
          sep >= 0 ? selectedPath.substring(sep + 1) : selectedPath;
      return VpnOptionValidators.normalizeProcessName(fileName);
    } on Object {
      return null;
    } finally {
      arena.releaseAll();
    }
  }
}

final windowsAppsScannerProvider = Provider<WindowsAppsScanner>(
  (ref) => const WindowsAppsScanner(),
);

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
    this.isBackgroundService = false,
  });

  final String exeName;
  final String displayName;
  final bool isRunning;
  final bool isBackgroundService;
}

/// Scans live running user processes and common Windows app folders without
/// elevated privileges or blocking the UI isolate, and provides a native `.exe`
/// file chooser for manual Split Tunneling additions.
class WindowsAppsScanner {
  const WindowsAppsScanner();

  /// Azadi VPN's own binaries must always stay exempt from user rule toggles.
  static const Set<String> _protectedCoreImages = <String>{
    'aether.exe',
    'azadivpnservice.exe',
    'sing-box.exe',
    'azadi_vpn.exe',
    'azadi-vpn.exe',
  };

  static const Set<String> _knownBackgroundImages = <String>{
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
    'adskflex.exe',
    'lmgrd.exe',
    'wmiprvse.exe',
    'aggregatorhost.exe',
    'smartscreen.exe',
    'msdtc.exe',
    'msiexec.exe',
    'trustedinstaller.exe',
    'tiworker.exe',
    'wslservice.exe',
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
    'explorer.exe': 'Windows Explorer',
  };

  /// Classifies OS daemons, `*Service*`, `*Updater*`, `*Helper*`, `svchost`,
  /// `conhost`, `RuntimeBroker`, `dllhost`, `SearchHost`, `adskflex`, and
  /// windowless system processes as background services.
  @visibleForTesting
  static bool classifyBackgroundService(
    String exeName, {
    String? sessionName,
    String? windowTitle,
  }) {
    final lower = exeName.trim().toLowerCase();
    if (lower.isEmpty) return false;
    if (_knownBackgroundImages.contains(lower)) {
      return true;
    }

    final stem = lower.endsWith('.exe')
        ? lower.substring(0, lower.length - 4)
        : lower;
    if (stem.contains('service') ||
        stem.contains('updater') ||
        stem.contains('helper') ||
        stem.contains('broker') ||
        stem.contains('crashpad') ||
        stem.contains('daemon') ||
        stem.contains('telemetry') ||
        stem.contains('adskflex') ||
        stem.endsWith('svc') ||
        stem.endsWith('host')) {
      return true;
    }

    if (_knownFriendlyNames.containsKey(lower)) {
      return false;
    }

    final session = sessionName?.trim().toLowerCase();
    if (session == 'services') {
      return true;
    }
    final title = windowTitle?.trim();
    if (title == 'N/A' || title == 'n/a') {
      return true;
    }
    return false;
  }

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
    final running = <String, ({String clean, bool isService})>{};
    try {
      final res = Process.runSync(
        'tasklist',
        const <String>['/V', '/FO', 'CSV', '/NH'],
        runInShell: false,
      );
      if (res.exitCode == 0) {
        final lines = (res.stdout as String? ?? '').split(RegExp(r'\r?\n'));
        for (final line in lines) {
          final fields = _parseCsvRow(line.trim());
          if (fields.isEmpty) continue;
          final rawName = fields[0];
          final clean = VpnOptionValidators.normalizeProcessName(rawName);
          if (clean == null) continue;
          final lower = clean.toLowerCase();
          if (_protectedCoreImages.contains(lower)) continue;

          final sessionName = fields.length > 2 ? fields[2] : null;
          final windowTitle = fields.length > 8 ? fields[8] : null;
          final isService = classifyBackgroundService(
            clean,
            sessionName: sessionName,
            windowTitle: windowTitle,
          );
          final existing = running[lower];
          if (existing == null) {
            running[lower] = (clean: clean, isService: isService);
          } else if (existing.isService && !isService) {
            // Prefer interactive user app classification if any instance owns a window.
            running[lower] = (clean: clean, isService: false);
          }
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
        maxItems: 180,
      );
      if (installed.length >= 180) break;
    }

    final merged = <String, WindowsInstalledApp>{};
    for (final entry in running.entries) {
      merged[entry.key] = WindowsInstalledApp(
        exeName: entry.value.clean,
        displayName: _friendlyNameFor(entry.value.clean),
        isRunning: true,
        isBackgroundService: entry.value.isService,
      );
    }
    for (final entry in installed.entries) {
      merged.putIfAbsent(
        entry.key,
        () => WindowsInstalledApp(
          exeName: entry.value,
          displayName: _friendlyNameFor(entry.value),
          isRunning: false,
          isBackgroundService: classifyBackgroundService(entry.value),
        ),
      );
    }

    final list = merged.values.toList(growable: false);
    list.sort((a, b) {
      if (a.isBackgroundService != b.isBackgroundService) {
        return a.isBackgroundService ? 1 : -1;
      }
      if (a.isRunning != b.isRunning) {
        return a.isRunning ? -1 : 1;
      }
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  static List<String> _parseCsvRow(String line) {
    if (line.isEmpty) return const <String>[];
    final result = <String>[];
    final current = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    result.add(current.toString());
    return result;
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
          if (_protectedCoreImages.contains(lower) ||
              lower.contains('unins') ||
              lower.contains('setup')) {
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

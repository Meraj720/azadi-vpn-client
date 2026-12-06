import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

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
    this.exePath,
  });

  final String exeName;
  final String displayName;
  final bool isRunning;
  final bool isBackgroundService;
  final String? exePath;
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

  static List<WindowsInstalledApp>? _sessionAppsCache;
  static DateTime? _sessionCacheTime;
  static final Map<String, Uint8List> _sessionIconCache = <String, Uint8List>{};

  static const Duration _sessionCacheTtl = Duration(seconds: 45);

  static const Set<String> _ignoredProgramDirs = <String>{
    'windowsapps',
    'common files',
    'reference assemblies',
    'dotnet',
    'microsoft sdks',
    'windows kits',
    'windowspowershell',
    'internet explorer',
    'windows mail',
    'windows media player',
    'windows defender',
    'uninstall information',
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

  /// Instant cached snapshot from the last Windows scan (0ms UI populate on reopen).
  List<WindowsInstalledApp>? get cachedApps =>
      runtimeType == WindowsAppsScanner ? _sessionAppsCache : null;

  /// Instant cached PNG icons extracted during this app session.
  Map<String, Uint8List> get cachedIcons =>
      runtimeType == WindowsAppsScanner
          ? Map<String, Uint8List>.unmodifiable(_sessionIconCache)
          : const <String, Uint8List>{};

  Future<List<WindowsInstalledApp>> scanInstalledAndRunningApps({
    bool forceRefresh = false,
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      return const <WindowsInstalledApp>[];
    }
    if (!forceRefresh &&
        _sessionAppsCache != null &&
        _sessionCacheTime != null &&
        DateTime.now().difference(_sessionCacheTime!) < _sessionCacheTtl) {
      return _sessionAppsCache!;
    }
    final list = await Isolate.run(_scanSync);
    if (runtimeType == WindowsAppsScanner) {
      _sessionAppsCache = list;
      _sessionCacheTime = DateTime.now();
    }
    return list;
  }

  /// Opens the native Windows file chooser filtered to `.exe` files and
  /// returns both the validated executable filename and its local disk path
  /// (used strictly for local UI icon extraction; never persisted in rules),
  /// or `null` if cancelled.
  Future<({String exeName, String? exePath})?> pickExecutableWithPath({
    String title = 'Select Application (.exe)',
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      return null;
    }
    return Isolate.run(() => _openExeDialogSync(title));
  }

  /// Convenience wrapper returning only the validated executable filename.
  Future<String?> pickExecutableName({
    String title = 'Select Application (.exe)',
  }) async {
    final picked = await pickExecutableWithPath(title: title);
    return picked?.exeName;
  }

  /// Extracts native 32-bit RGBA PNG icons for a map of `exeLower -> iconPath`
  /// on a background isolate so the UI list stays responsive.
  Future<Map<String, Uint8List>> loadAppIconsPng(
    Map<String, String> exeNameToPath,
  ) async {
    if (kIsWeb || !Platform.isWindows || exeNameToPath.isEmpty) {
      return const <String, Uint8List>{};
    }
    final cachedHits = <String, Uint8List>{};
    final toExtract = <String, String>{};
    for (final entry in exeNameToPath.entries) {
      final key = entry.key.toLowerCase();
      final cached = _sessionIconCache[key];
      if (cached != null) {
        cachedHits[key] = cached;
      } else if (entry.value.isNotEmpty) {
        toExtract[key] = entry.value;
      }
    }
    if (toExtract.isEmpty) {
      return cachedHits;
    }
    final extracted = await Isolate.run(() => _extractIconsBatchSync(toExtract));
    if (runtimeType == WindowsAppsScanner && extracted.isNotEmpty) {
      _sessionIconCache.addAll(extracted);
    }
    return <String, Uint8List>{...cachedHits, ...extracted};
  }

  static List<WindowsInstalledApp> _scanSync() {
    // 1. Native Win32 running process + visible window enumeration (~5-15ms,
    //    ~1000x faster than spawning `tasklist /V`).
    final running = _enumerateRunningProcessesWin32();

    // 2. Start Menu & Desktop `.lnk` shortcuts (~20-50ms) for friendly app
    //    names and exact shortcut icons / targets.
    final shortcuts = _scanStartMenuShortcutsSync();

    // 3. Fast filtered Program Files / LOCALAPPDATA\Programs scan (~50-150ms)
    //    for portable or non-Start-Menu applications.
    final installed = <String, ({String clean, String path})>{};
    final roots = <String>[
      if (Platform.environment['LOCALAPPDATA'] case final localApp?
          when localApp.isNotEmpty)
        '$localApp\\Programs',
      if (Platform.environment['APPDATA'] case final appData?
          when appData.isNotEmpty) ...<String>[
        '$appData\\Telegram Desktop',
        '$appData\\Spotify',
      ],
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
        maxItems: 160,
      );
      if (installed.length >= 160) break;
    }

    final merged = <String, WindowsInstalledApp>{};
    for (final entry in running.entries) {
      final sc = shortcuts[entry.key];
      final dirMatch = installed[entry.key];
      merged[entry.key] = WindowsInstalledApp(
        exeName: entry.value.clean,
        displayName: sc?.displayName ?? _friendlyNameFor(entry.value.clean),
        isRunning: true,
        isBackgroundService: entry.value.isService,
        exePath: sc?.iconPath ?? entry.value.exePath ?? dirMatch?.path,
      );
    }
    for (final entry in shortcuts.entries) {
      merged.putIfAbsent(
        entry.key,
        () => WindowsInstalledApp(
          exeName: entry.value.cleanExe,
          displayName: entry.value.displayName,
          isRunning: false,
          isBackgroundService: classifyBackgroundService(entry.value.cleanExe),
          exePath: entry.value.iconPath,
        ),
      );
    }
    for (final entry in installed.entries) {
      merged.putIfAbsent(
        entry.key,
        () => WindowsInstalledApp(
          exeName: entry.value.clean,
          displayName: _friendlyNameFor(entry.value.clean),
          isRunning: false,
          isBackgroundService: classifyBackgroundService(entry.value.clean),
          exePath: entry.value.path,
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

  static Map<String, ({String clean, bool isService, String? exePath})>
      _enumerateRunningProcessesWin32() {
    final running =
        <String, ({String clean, bool isService, String? exePath})>{};
    final arena = Arena();
    try {
      // Collect PIDs that own at least one visible top-level window.
      final visibleWindowPids = <int>{};
      final wndPidPtr = arena<Uint32>();
      final enumProc = NativeCallable<WNDENUMPROC>.isolateLocal(
        (Pointer hwndPtr, int lParam) {
          final hwnd = HWND(hwndPtr);
          if (IsWindowVisible(hwnd)) {
            GetWindowThreadProcessId(hwnd, wndPidPtr);
            final pid = wndPidPtr.value;
            if (pid != 0) {
              visibleWindowPids.add(pid);
            }
          }
          return TRUE;
        },
        exceptionalReturn: FALSE,
      );
      try {
        EnumWindows(enumProc.nativeFunction, LPARAM(0));
      } finally {
        enumProc.close();
      }

      const maxPids = 2048;
      final pidArray = arena<Uint32>(maxPids);
      final bytesReturned = arena<Uint32>();
      if (!EnumProcesses(pidArray, maxPids * sizeOf<Uint32>(), bytesReturned)
          .value) {
        return running;
      }
      final count =
          (bytesReturned.value ~/ sizeOf<Uint32>()).clamp(0, maxPids);
      final sessionPtr = arena<Uint32>();

      for (var i = 0; i < count; i++) {
        final pid = pidArray[i];
        if (pid <= 4) continue;
        final procPath = _queryProcessExePath(pid);
        if (procPath == null || procPath.isEmpty) continue;
        final sep = procPath.lastIndexOf(RegExp(r'[\\/]'));
        final fileName = sep >= 0 ? procPath.substring(sep + 1) : procPath;
        final clean = VpnOptionValidators.normalizeProcessName(fileName);
        if (clean == null) continue;
        final lower = clean.toLowerCase();
        if (_protectedCoreImages.contains(lower)) continue;

        final hasSession = ProcessIdToSessionId(pid, sessionPtr).value;
        final sessionId = hasSession ? sessionPtr.value : 1;
        final isService = classifyBackgroundService(
          clean,
          sessionName: sessionId == 0 ? 'Services' : 'Console',
          windowTitle: visibleWindowPids.contains(pid) ? 'Visible' : 'N/A',
        );

        final existing = running[lower];
        if (existing == null) {
          running[lower] = (
            clean: clean,
            isService: isService,
            exePath: procPath,
          );
        } else {
          running[lower] = (
            clean: clean,
            isService: existing.isService && isService,
            exePath: existing.exePath ?? procPath,
          );
        }
      }
    } on Object {
      // Best-effort process enumeration.
    } finally {
      arena.releaseAll();
    }
    return running;
  }

  static Map<String, ({String cleanExe, String displayName, String iconPath})>
      _scanStartMenuShortcutsSync() {
    final shortcuts =
        <String, ({String cleanExe, String displayName, String iconPath})>{};
    final roots = <String>[
      if (Platform.environment['APPDATA'] case final appData?
          when appData.isNotEmpty)
        '$appData\\Microsoft\\Windows\\Start Menu\\Programs',
      if (Platform.environment['ProgramData'] case final progData?
          when progData.isNotEmpty)
        '$progData\\Microsoft\\Windows\\Start Menu\\Programs',
      if (Platform.environment['USERPROFILE'] case final userProfile?
          when userProfile.isNotEmpty)
        '$userProfile\\Desktop',
    ];

    final lnkFiles = <File>[];
    for (final root in roots) {
      _collectLnkFiles(Directory(root), depth: 0, maxDepth: 2, out: lnkFiles);
      if (lnkFiles.length >= 260) break;
    }
    if (lnkFiles.isEmpty) return shortcuts;

    final coRes = CoInitializeEx(COINIT_APARTMENTTHREADED);
    final comInitOk = coRes == S_OK || coRes == S_FALSE;
    final arena = Arena();
    IShellLink? shellLink;
    IPersistFile? persistFile;
    try {
      final clsidPtr = GUID.fromComponents(
        0x00021401,
        0,
        0,
        Uint8List.fromList(const <int>[0xC0, 0, 0, 0, 0, 0, 0, 0x46]),
      ).toNative(allocator: arena);
      shellLink = CoCreateInstance<IShellLink>(
        clsidPtr,
        null,
        CLSCTX_INPROC_SERVER,
      );
      persistFile = IPersistFile.from(shellLink);

      const cap = 520;
      final targetBuf = arena<Uint16>(cap);
      final argsBuf = arena<Uint16>(cap);
      final iconLocBuf = arena<Uint16>(cap);
      final iconIdxPtr = arena<Int32>();
      final findData = arena<WIN32_FIND_DATA>();

      for (final file in lnkFiles) {
        final lnkPath = file.path;
        final lnkSep = lnkPath.lastIndexOf(Platform.pathSeparator);
        final lnkName = lnkSep >= 0 ? lnkPath.substring(lnkSep + 1) : lnkPath;
        final lowerLnkName = lnkName.toLowerCase();
        if (lowerLnkName.contains('uninstall') ||
            lowerLnkName.contains('readme') ||
            lowerLnkName.contains('help') ||
            lowerLnkName.contains('website') ||
            lowerLnkName.contains('documentation')) {
          continue;
        }
        try {
          final lnkPtr = lnkPath.toNativeUtf16(allocator: arena);
          persistFile.load(PCWSTR(lnkPtr), STGM_READ);
          targetBuf[0] = 0;
          shellLink.getPath(PWSTR(targetBuf.cast<Utf16>()), cap, findData, 0);
          var targetPath = targetBuf.cast<Utf16>().toDartString().trim();
          if (targetPath.isEmpty) continue;

          // Resolve Squirrel-style Update.exe --processStart Foo.exe shortcuts.
          if (targetPath.toLowerCase().endsWith('\\update.exe')) {
            argsBuf[0] = 0;
            shellLink.getArguments(PWSTR(argsBuf.cast<Utf16>()), cap);
            final args = argsBuf.cast<Utf16>().toDartString();
            final m = RegExp(
              r'--processStart(?:=|\s+)"?([^"\s]+\.exe)"?',
              caseSensitive: false,
            ).firstMatch(args);
            if (m != null) {
              final exeArg = m.group(1)!;
              final baseDir = File(targetPath).parent.path;
              final directCandidate = '$baseDir\\$exeArg';
              if (File(directCandidate).existsSync()) {
                targetPath = directCandidate;
              } else {
                try {
                  for (final sub in Directory(baseDir).listSync(followLinks: false)) {
                    if (sub is Directory) {
                      final candidate = '${sub.path}\\$exeArg';
                      if (File(candidate).existsSync()) {
                        targetPath = candidate;
                        break;
                      }
                    }
                  }
                } on Object {
                  // Ignore inaccessible subfolder.
                }
              }
            }
          }

          if (!targetPath.toLowerCase().endsWith('.exe')) continue;
          final tSep = targetPath.lastIndexOf(RegExp(r'[\\/]'));
          final targetFileName =
              tSep >= 0 ? targetPath.substring(tSep + 1) : targetPath;
          final targetLower = targetFileName.toLowerCase();
          if (_protectedCoreImages.contains(targetLower) ||
              targetLower.contains('unins') ||
              targetLower.contains('setup') ||
              targetLower == 'update.exe' ||
              targetLower == 'cmd.exe' ||
              targetLower == 'powershell.exe' ||
              targetLower == 'pwsh.exe' ||
              targetLower == 'msiexec.exe' ||
              targetLower == 'rundll32.exe' ||
              targetLower == 'conhost.exe') {
            continue;
          }
          final cleanExe =
              VpnOptionValidators.normalizeProcessName(targetFileName);
          if (cleanExe == null) continue;

          iconLocBuf[0] = 0;
          iconIdxPtr.value = 0;
          shellLink.getIconLocation(
            PWSTR(iconLocBuf.cast<Utf16>()),
            cap,
            iconIdxPtr,
          );
          final iconLoc = iconLocBuf.cast<Utf16>().toDartString().trim();
          var chosenIconPath = targetPath;
          if (iconLoc.toLowerCase().endsWith('.ico') &&
              File(iconLoc).existsSync()) {
            chosenIconPath = iconLoc;
          } else if (!File(targetPath).existsSync()) {
            chosenIconPath = lnkPath;
          }

          final displayName = lowerLnkName.endsWith('.lnk')
              ? lnkName.substring(0, lnkName.length - 4).trim()
              : lnkName;
          if (displayName.isEmpty) continue;

          shortcuts.putIfAbsent(
            cleanExe.toLowerCase(),
            () => (
              cleanExe: cleanExe,
              displayName: displayName,
              iconPath: chosenIconPath,
            ),
          );
        } on Object {
          // Skip broken or unreadable shortcut.
        }
      }
    } on Object {
      // Best-effort shortcut resolution.
    } finally {
      persistFile?.release();
      shellLink?.release();
      arena.releaseAll();
      if (comInitOk) {
        CoUninitialize();
      }
    }
    return shortcuts;
  }

  static void _collectLnkFiles(
    Directory dir, {
    required int depth,
    required int maxDepth,
    required List<File> out,
  }) {
    if (out.length >= 260) return;
    try {
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync(followLinks: false)) {
        if (out.length >= 260) break;
        if (entity is File) {
          if (entity.path.toLowerCase().endsWith('.lnk')) {
            out.add(entity);
          }
        } else if (entity is Directory && depth < maxDepth) {
          _collectLnkFiles(
            entity,
            depth: depth + 1,
            maxDepth: maxDepth,
            out: out,
          );
        }
      }
    } on Object {
      // Skip protected folders.
    }
  }

  static String? _queryProcessExePath(int pid) {
    final openRes = OpenProcess(
      PROCESS_QUERY_LIMITED_INFORMATION,
      false,
      pid,
    );
    final handle = openRes.value;
    if (!handle.isValid) return null;
    final arena = Arena();
    try {
      const cap = 520;
      final buf = arena<Uint16>(cap);
      final sizePtr = arena<Uint32>()..value = cap;
      final qRes = QueryFullProcessImageName(
        handle,
        PROCESS_NAME_WIN32,
        PWSTR(buf.cast<Utf16>()),
        sizePtr,
      );
      if (!qRes.value) return null;
      final path = buf.cast<Utf16>().toDartString();
      return path.isEmpty ? null : path;
    } on Object {
      return null;
    } finally {
      handle.close();
      arena.releaseAll();
    }
  }

  static void _scanDirectoryForExes(
    Directory dir, {
    required int depth,
    required int maxDepth,
    required Map<String, ({String clean, String path})> outByLower,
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
            outByLower.putIfAbsent(
              clean.toLowerCase(),
              () => (clean: clean, path: entity.path),
            );
          }
        } else if (entity is Directory && depth < maxDepth) {
          final sep = entity.path.lastIndexOf(Platform.pathSeparator);
          final dirName =
              sep >= 0 ? entity.path.substring(sep + 1).toLowerCase() : '';
          if (_ignoredProgramDirs.contains(dirName)) continue;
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

  static ({String exeName, String? exePath})? _openExeDialogSync(String title) {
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
      final clean = VpnOptionValidators.normalizeProcessName(fileName);
      if (clean == null) return null;
      return (exeName: clean, exePath: selectedPath);
    } on Object {
      return null;
    } finally {
      arena.releaseAll();
    }
  }

  static Map<String, Uint8List> _extractIconsBatchSync(
    Map<String, String> exeNameToPath,
  ) {
    final result = <String, Uint8List>{};
    final coRes = CoInitializeEx(COINIT_APARTMENTTHREADED);
    final comInitOk = coRes == S_OK || coRes == S_FALSE;
    try {
      for (final entry in exeNameToPath.entries) {
        final png = _extractSingleExeIconPngSync(entry.value);
        if (png != null && png.isNotEmpty) {
          result[entry.key.toLowerCase()] = png;
        }
      }
    } finally {
      if (comInitOk) {
        CoUninitialize();
      }
    }
    return result;
  }

  static Uint8List? _extractSingleExeIconPngSync(String exePath) {
    if (exePath.isEmpty || !File(exePath).existsSync()) {
      return null;
    }
    final arena = Arena();
    try {
      final pathPtr = exePath.toNativeUtf16(allocator: arena);
      final psfi = arena<SHFILEINFO>();
      final ok = SHGetFileInfo(
        PCWSTR(pathPtr),
        FILE_ATTRIBUTE_NORMAL,
        psfi,
        sizeOf<SHFILEINFO>(),
        SHGFI_FLAGS(SHGFI_ICON | SHGFI_LARGEICON),
      );
      if (ok == 0) return null;
      final hIcon = psfi.ref.hIcon;
      if (!hIcon.isValid) return null;

      try {
        final pIconInfo = arena<ICONINFO>();
        if (!GetIconInfo(hIcon, pIconInfo).value) {
          return null;
        }
        final hColor = pIconInfo.ref.hbmColor;
        final hMask = pIconInfo.ref.hbmMask;
        try {
          if (!hColor.isValid) return null;
          final pBitmap = arena<BITMAP>();
          if (GetObject(HGDIOBJ(hColor), sizeOf<BITMAP>(), pBitmap) == 0) {
            return null;
          }
          final width = pBitmap.ref.bmWidth;
          final height = pBitmap.ref.bmHeight.abs();
          if (width <= 0 || width > 256 || height <= 0 || height > 256) {
            return null;
          }

          final screenDc = GetDC(null);
          if (!screenDc.isValid) return null;
          try {
            final pBmi = arena<BITMAPINFO>();
            pBmi.ref.bmiHeader
              ..biSize = sizeOf<BITMAPINFOHEADER>()
              ..biWidth = width
              ..biHeight = -height
              ..biPlanes = 1
              ..biBitCount = 32
              ..biCompression = BI_RGB;

            final byteCount = width * height * 4;
            final colorPixelsPtr = arena<Uint8>(byteCount);
            final lines = GetDIBits(
              screenDc,
              hColor,
              0,
              height,
              colorPixelsPtr,
              pBmi,
              DIB_RGB_COLORS,
            );
            if (lines == 0) return null;

            final bgra = colorPixelsPtr.asTypedList(byteCount);
            var hasAlpha = false;
            for (var i = 3; i < byteCount; i += 4) {
              if (bgra[i] != 0) {
                hasAlpha = true;
                break;
              }
            }

            Uint8List? maskBgra;
            if (!hasAlpha && hMask.isValid) {
              final maskPixelsPtr = arena<Uint8>(byteCount);
              final maskLines = GetDIBits(
                screenDc,
                hMask,
                0,
                height,
                maskPixelsPtr,
                pBmi,
                DIB_RGB_COLORS,
              );
              if (maskLines > 0) {
                maskBgra = maskPixelsPtr.asTypedList(byteCount);
              }
            }

            final rgba = Uint8List(byteCount);
            var anyVisible = false;
            for (var i = 0; i < byteCount; i += 4) {
              final b = bgra[i];
              final g = bgra[i + 1];
              final r = bgra[i + 2];
              var a = bgra[i + 3];
              if (!hasAlpha) {
                a = (maskBgra != null && maskBgra[i] != 0) ? 0 : 255;
              }
              if (a != 0) {
                anyVisible = true;
              }
              rgba[i] = r;
              rgba[i + 1] = g;
              rgba[i + 2] = b;
              rgba[i + 3] = a;
            }
            if (!anyVisible) return null;
            return encodeRgbaToPng(rgba, width, height);
          } finally {
            ReleaseDC(null, screenDc);
          }
        } finally {
          if (hColor.isValid) DeleteObject(HGDIOBJ(hColor));
          if (hMask.isValid) DeleteObject(HGDIOBJ(hMask));
        }
      } finally {
        hIcon.close();
      }
    } on Object {
      return null;
    } finally {
      arena.releaseAll();
    }
  }

  /// Encodes raw top-down RGBA pixels into a valid uncompressed-filter PNG.
  @visibleForTesting
  static Uint8List encodeRgbaToPng(Uint8List rgba, int width, int height) {
    final rowStride = width * 4;
    final raw = Uint8List((rowStride + 1) * height);
    for (var y = 0; y < height; y++) {
      final dstOffset = y * (rowStride + 1);
      final srcOffset = y * rowStride;
      raw[dstOffset] = 0; // Filter type 0 (None)
      raw.setRange(dstOffset + 1, dstOffset + 1 + rowStride, rgba, srcOffset);
    }

    final compressed = Uint8List.fromList(zlib.encode(raw));
    final ihdr = ByteData(13)
      ..setUint32(0, width)
      ..setUint32(4, height)
      ..setUint8(8, 8) // bit depth
      ..setUint8(9, 6) // RGBA
      ..setUint8(10, 0)
      ..setUint8(11, 0)
      ..setUint8(12, 0);

    final out = BytesBuilder(copy: false)
      ..add(const <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    _writePngChunk(out, 'IHDR', ihdr.buffer.asUint8List());
    _writePngChunk(out, 'IDAT', compressed);
    _writePngChunk(out, 'IEND', const <int>[]);
    return out.toBytes();
  }

  static void _writePngChunk(BytesBuilder out, String type, List<int> data) {
    final header = ByteData(4)..setUint32(0, data.length);
    out.add(header.buffer.asUint8List());
    final typeBytes = type.codeUnits;
    out.add(typeBytes);
    if (data.isNotEmpty) {
      out.add(data);
    }
    final crcInput = BytesBuilder(copy: false)
      ..add(typeBytes)
      ..add(data);
    final crc = _crc32(crcInput.toBytes());
    final crcBytes = ByteData(4)..setUint32(0, crc);
    out.add(crcBytes.buffer.asUint8List());
  }

  static final List<int> _crc32Table = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
    }
    return c;
  }, growable: false);

  static int _crc32(List<int> bytes) {
    var c = 0xFFFFFFFF;
    for (final b in bytes) {
      c = _crc32Table[(c ^ b) & 0xFF] ^ (c >>> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}

final windowsAppsScannerProvider = Provider<WindowsAppsScanner>(
  (ref) => const WindowsAppsScanner(),
);

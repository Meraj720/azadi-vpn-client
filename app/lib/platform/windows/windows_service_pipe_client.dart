import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart';

class WindowsServiceResponse {
  const WindowsServiceResponse({
    required this.ok,
    required this.status,
    required this.serviceMode,
    required this.reconnecting,
    required this.uptimeSec,
    required this.socksPort,
    this.clashApiPort = 0,
    this.tunStack,
    this.engineKey,
    this.errorCode,
    this.message,
    this.serviceExePath,
    this.serviceFileSize = 0,
    this.serviceMtimeMs = 0,
    this.lastDiagnostic,
    this.killSwitchActive = false,
    this.hasQuickReconnectCache = false,
  });

  final bool ok;
  final String status;
  final bool serviceMode;
  final bool reconnecting;
  final int uptimeSec;
  final int socksPort;
  final int clashApiPort;
  final String? tunStack;
  final String? engineKey;
  final String? errorCode;
  final String? message;
  final String? serviceExePath;
  final int serviceFileSize;
  final int serviceMtimeMs;
  final String? lastDiagnostic;
  final bool killSwitchActive;
  final bool hasQuickReconnectCache;

  factory WindowsServiceResponse.fromMap(Map<String, Object?> map) {
    return WindowsServiceResponse(
      ok: map['ok'] == true,
      status: map['status'] as String? ?? 'idle',
      serviceMode: map['serviceMode'] == true,
      reconnecting: map['reconnecting'] == true,
      uptimeSec: (map['uptimeSec'] as num?)?.toInt() ?? 0,
      socksPort: (map['socksPort'] as num?)?.toInt() ?? 0,
      clashApiPort: (map['clashApiPort'] as num?)?.toInt() ?? 0,
      tunStack: map['tunStack'] as String?,
      engineKey: map['engineKey'] as String?,
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
      serviceExePath: map['serviceExePath'] as String?,
      serviceFileSize: (map['serviceFileSize'] as num?)?.toInt() ?? 0,
      serviceMtimeMs: (map['serviceMtimeMs'] as num?)?.toInt() ?? 0,
      lastDiagnostic: map['lastDiagnostic'] as String?,
      killSwitchActive: map['killSwitchActive'] == true,
      hasQuickReconnectCache: map['hasQuickReconnectCache'] == true,
    );
  }
}

class WindowsServiceException implements Exception {
  const WindowsServiceException({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;

  @override
  String toString() => 'WindowsServiceException($code: $message)';
}

/// Communicates over `\\.\pipe\AzadiVpnService` with the privileged
/// `AzadiVpnService.exe` service (zero daily UAC when registered in SCM, with a
/// clean one-time UAC elevation fallback for Portable/dev runs).
class WindowsServicePipeClient {
  static const String pipeName = r'\\.\pipe\AzadiVpnService';
  static const String serviceName = 'AzadiVpnService';
  static const int _errorFileNotFound = 2;
  static const int _errorPipeBusy = 231;
  static const int _scManagerConnect = 0x0001;
  static const int _serviceQueryStatus = 0x0004;
  static const int _serviceStart = 0x0010;
  static const int _serviceStop = 0x0020;
  static const int _serviceControlStop = 1;
  static const int _serviceStopped = 1;
  static const int _serviceRunning = 4;

  Future<bool>? _pendingEnsureReady;

  static String? resolveServiceExecutablePath() {
    final exeDir = File(Platform.resolvedExecutable).parent;
    final adjacent = File(
      '${exeDir.path}${Platform.pathSeparator}AzadiVpnService.exe',
    );
    if (adjacent.existsSync()) {
      return adjacent.path;
    }
    return null;
  }

  Future<bool> isServiceInstalled() async {
    if (kIsWeb || !Platform.isWindows) return false;
    return Isolate.run(_isServiceInstalledSync);
  }

  Future<bool> isPipeAvailable() async {
    if (kIsWeb || !Platform.isWindows) return false;
    final ping = await tryPing();
    return ping != null && ping.ok;
  }

  Future<WindowsServiceResponse?> tryPing({bool quickProbe = true}) async {
    try {
      return await sendCommand(
        const <String, Object?>{'op': 'ping'},
        notFoundRetries: quickProbe ? 1 : 6,
      );
    } on Object {
      return null;
    }
  }

  /// Ensures the privileged pipe endpoint is reachable for TUN mode:
  /// 1. If already responding, returns immediately (zero UAC).
  /// 2. If `AzadiVpnService` is installed in SCM, starts it (zero UAC).
  /// 3. Otherwise launches `AzadiVpnService.exe --standalone-pipe --parent-pid`
  ///    with a single OS elevation prompt (or returns false if cancelled).
  Future<bool> ensureServiceReady({bool allowElevationPrompt = true}) async {
    final existing = _pendingEnsureReady;
    if (existing != null) {
      return existing;
    }
    final future = _ensureServiceReadyImpl(
      allowElevationPrompt: allowElevationPrompt,
    );
    _pendingEnsureReady = future;
    try {
      return await future;
    } finally {
      if (identical(_pendingEnsureReady, future)) {
        _pendingEnsureReady = null;
      }
    }
  }

  bool _isRunningServiceStale(WindowsServiceResponse ping, String diskSvcPath) {
    final diskFile = File(diskSvcPath);
    if (!diskFile.existsSync()) return false;
    final runningPath = ping.serviceExePath?.trim() ?? '';
    if (runningPath.isEmpty) {
      // Older AzadiVpnService.exe builds did not report binary metadata.
      return true;
    }
    if (runningPath.toLowerCase() != diskSvcPath.toLowerCase()) {
      return true;
    }
    final stat = diskFile.statSync();
    if (ping.serviceFileSize > 0 && ping.serviceFileSize != stat.size) {
      return true;
    }
    final diskMtimeMs = stat.modified.millisecondsSinceEpoch;
    if (ping.serviceMtimeMs > 0 &&
        (ping.serviceMtimeMs - diskMtimeMs).abs() > 2000) {
      return true;
    }
    return false;
  }

  Future<bool> _ensureServiceReadyImpl({
    required bool allowElevationPrompt,
  }) async {
    final svcPath = resolveServiceExecutablePath();
    final initialPing = await tryPing();
    if (initialPing != null && initialPing.ok) {
      if (svcPath == null || !_isRunningServiceStale(initialPing, svcPath)) {
        return true;
      }

      // Running AzadiVpnService.exe is from an older build or another folder:
      // stop it cleanly so the updated binary next to azadi_vpn.exe takes over.
      try {
        await sendCommand(const <String, Object?>{'op': 'stop'});
      } on Object {
        // Best-effort process cleanup inside old service before stop.
      }
      if (initialPing.serviceMode) {
        await Isolate.run(_tryStopInstalledServiceSync);
      }
      for (var i = 0; i < 20; i++) {
        if (!(await isPipeAvailable())) break;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }

      final samePathInScm = initialPing.serviceMode &&
          initialPing.serviceExePath?.toLowerCase() == svcPath.toLowerCase();
      if (!samePathInScm &&
          initialPing.serviceMode &&
          allowElevationPrompt) {
        await Isolate.run(() => _launchElevatedSync(svcPath, '--install'));
        for (var i = 0; i < 20; i++) {
          if (await isPipeAvailable()) return true;
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
    }

    final startedByScm = await Isolate.run(_tryStartInstalledServiceSync);
    if (startedByScm) {
      for (var i = 0; i < 12; i++) {
        final ping = await tryPing();
        if (ping != null && ping.ok) {
          if (svcPath != null &&
              _isRunningServiceStale(ping, svcPath) &&
              allowElevationPrompt) {
            await Isolate.run(_tryStopInstalledServiceSync);
            await Isolate.run(() => _launchElevatedSync(svcPath, '--install'));
            for (var j = 0; j < 20; j++) {
              if (await isPipeAvailable()) return true;
              await Future<void>.delayed(const Duration(milliseconds: 250));
            }
          }
          return true;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }

    if (!allowElevationPrompt || svcPath == null) {
      return false;
    }

    final parentPid = pid;
    final launched = await Isolate.run(
      () => _launchElevatedSync(
        svcPath,
        '--standalone-pipe --parent-pid $parentPid',
      ),
    );
    if (!launched) {
      return false;
    }

    for (var i = 0; i < 20; i++) {
      if (await isPipeAvailable()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return false;
  }

  /// One-time UAC prompt to permanently register `AzadiVpnService` with Windows
  /// SCM so daily launches/connections require zero UAC prompts.
  Future<bool> installWindowsService() async {
    if (kIsWeb || !Platform.isWindows) return false;
    final svcPath = resolveServiceExecutablePath();
    if (svcPath == null) return false;
    final ok = await Isolate.run(() => _launchElevatedSync(svcPath, '--install'));
    if (!ok) return false;
    for (var i = 0; i < 20; i++) {
      if (await isPipeAvailable()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return await isServiceInstalled();
  }

  /// Removes `AzadiVpnService` from Windows SCM cleanly.
  Future<bool> uninstallWindowsService() async {
    if (kIsWeb || !Platform.isWindows) return false;
    final svcPath = resolveServiceExecutablePath();
    if (svcPath == null) return false;
    final ok = await Isolate.run(
      () => _launchElevatedSync(svcPath, '--uninstall'),
    );
    if (!ok) return false;
    for (var i = 0; i < 15; i++) {
      if (!(await isServiceInstalled())) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return !(await isServiceInstalled());
  }

  Future<WindowsServiceResponse> sendCommand(
    Map<String, Object?> payload, {
    int notFoundRetries = 10,
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      throw const WindowsServiceException(
        code: 'CORE_UNAVAILABLE',
        message: 'Windows service IPC is only available on Windows.',
      );
    }

    final encoded = '${jsonEncode(payload)}\n';
    final rawReply = await Isolate.run(
      () => _transactPipeSync(encoded, notFoundRetries: notFoundRetries),
    );
    final decoded = jsonDecode(rawReply);
    if (decoded is! Map<String, Object?>) {
      throw const WindowsServiceException(
        code: 'CORE_UNAVAILABLE',
        message: 'Malformed IPC response from AzadiVpnService.',
      );
    }
    return WindowsServiceResponse.fromMap(decoded);
  }

  static bool _isServiceInstalledSync() {
    return using((arena) {
      final Win32Result(value: scm, error: _) =
          OpenSCManager(null, null, _scManagerConnect);
      if (scm.address == 0) return false;
      try {
        final Win32Result(value: svc, error: _) = OpenService(
          scm,
          serviceName.toPcwstr(allocator: arena),
          _serviceQueryStatus,
        );
        if (svc.address == 0) return false;
        CloseServiceHandle(svc);
        return true;
      } finally {
        CloseServiceHandle(scm);
      }
    });
  }

  static bool _tryStopInstalledServiceSync() {
    return using((arena) {
      final Win32Result(value: scm, error: _) =
          OpenSCManager(null, null, _scManagerConnect);
      if (scm.address == 0) return false;
      try {
        final Win32Result(value: svc, error: _) = OpenService(
          scm,
          serviceName.toPcwstr(allocator: arena),
          _serviceQueryStatus | _serviceStop,
        );
        if (svc.address == 0) return false;
        try {
          final status = arena<SERVICE_STATUS>();
          if (QueryServiceStatus(svc, status).value &&
              status.ref.dwCurrentState == _serviceStopped) {
            return true;
          }
          ControlService(svc, _serviceControlStop, status);
          for (var i = 0; i < 20; i++) {
            Sleep(150);
            if (QueryServiceStatus(svc, status).value &&
                status.ref.dwCurrentState == _serviceStopped) {
              return true;
            }
          }
          return false;
        } finally {
          CloseServiceHandle(svc);
        }
      } finally {
        CloseServiceHandle(scm);
      }
    });
  }

  static bool _tryStartInstalledServiceSync() {
    return using((arena) {
      final Win32Result(value: scm, error: _) =
          OpenSCManager(null, null, _scManagerConnect);
      if (scm.address == 0) return false;
      try {
        final Win32Result(value: svc, error: _) = OpenService(
          scm,
          serviceName.toPcwstr(allocator: arena),
          _serviceQueryStatus | _serviceStart,
        );
        if (svc.address == 0) return false;
        try {
          final status = arena<SERVICE_STATUS>();
          if (QueryServiceStatus(svc, status).value &&
              status.ref.dwCurrentState == _serviceRunning) {
            return true;
          }
          final started = StartService(svc, 0, null);
          return started.value;
        } finally {
          CloseServiceHandle(svc);
        }
      } finally {
        CloseServiceHandle(scm);
      }
    });
  }

  static bool _launchElevatedSync(String exePath, String arguments) {
    return using((arena) {
      final res = ShellExecute(
        null,
        'runas'.toPcwstr(allocator: arena),
        exePath.toPcwstr(allocator: arena),
        arguments.toPcwstr(allocator: arena),
        File(exePath).parent.path.toPcwstr(allocator: arena),
        SW_HIDE,
      );
      return res.address > 32;
    });
  }

  static String _transactPipeSync(
    String requestLine, {
    int notFoundRetries = 10,
  }) {
    return using((arena) {
      final pipePtr = pipeName.toPcwstr(allocator: arena);
      HANDLE? handle;
      WIN32_ERROR lastError = NO_ERROR;
      var notFoundLeft = notFoundRetries < 0 ? 0 : notFoundRetries;

      for (var attempt = 0; attempt < 35; attempt++) {
        final Win32Result(value: hPipe, error: err) = CreateFile(
          pipePtr,
          GENERIC_READ | GENERIC_WRITE,
          FILE_SHARE_NONE,
          null,
          OPEN_EXISTING,
          FILE_ATTRIBUTE_NORMAL,
          null,
        );
        if (hPipe != INVALID_HANDLE_VALUE) {
          handle = hPipe;
          break;
        }
        lastError = err;
        if (err.code == _errorFileNotFound) {
          if (notFoundLeft-- <= 0) break;
          Sleep(150);
          continue;
        }
        if (err.code == _errorPipeBusy) {
          Sleep(100);
          continue;
        }
        break;
      }

      if (handle == null) {
        throw WindowsServiceException(
          code: 'CORE_UNAVAILABLE',
          message: 'Named pipe open failed (Win32 error ${lastError.code}).',
        );
      }

      try {
        final reqBytes = utf8.encode(requestLine);
        final writeBuf = arena<Uint8>(reqBytes.length);
        writeBuf.asTypedList(reqBytes.length).setAll(0, reqBytes);
        final writtenPtr = arena<Uint32>();

        final Win32Result(value: wroteOk, error: writeErr) = WriteFile(
          handle,
          writeBuf,
          reqBytes.length,
          writtenPtr,
          null,
        );
        if (!wroteOk || writtenPtr.value != reqBytes.length) {
          throw WindowsServiceException(
            code: 'CORE_UNAVAILABLE',
            message: 'Named pipe write failed (Win32 error ${writeErr.code}).',
          );
        }

        const chunkSize = 4096;
        final readBuf = arena<Uint8>(chunkSize);
        final readPtr = arena<Uint32>();
        final accumulated = <int>[];

        while (accumulated.length < 65536) {
          final Win32Result(value: readOk, error: readErr) =
              ReadFile(handle, readBuf, chunkSize, readPtr, null);
          if (!readOk || readPtr.value == 0) {
            if (accumulated.isNotEmpty) break;
            throw WindowsServiceException(
              code: 'CORE_UNAVAILABLE',
              message: 'Named pipe read failed (Win32 error ${readErr.code}).',
            );
          }
          accumulated.addAll(readBuf.asTypedList(readPtr.value));
          if (accumulated.contains(0x0A)) {
            break;
          }
        }

        final text = utf8.decode(accumulated).trim();
        if (text.isEmpty) {
          throw const WindowsServiceException(
            code: 'CORE_UNAVAILABLE',
            message: 'Empty reply from AzadiVpnService.',
          );
        }
        return text;
      } finally {
        CloseHandle(handle);
      }
    });
  }
}

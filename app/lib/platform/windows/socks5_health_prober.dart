import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/constants/endpoint_constants.dart';

/// Probes live internet connectivity over a local SOCKS5 loopback proxy via
/// RFC 1928 domain-name tunneling + TLS + HTTPS 204 without leaking local DNS.
abstract final class Socks5HealthProber {
  static Future<bool> waitForTcpPort({
    required int port,
    int hostTimeoutMs = 8000,
    bool Function()? isProcessAlive,
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(Duration(milliseconds: hostTimeoutMs));
    while (DateTime.now().isBefore(deadline)) {
      if (isCancelled?.call() == true) return false;
      if (isProcessAlive != null && !isProcessAlive()) return false;
      try {
        final socket = await Socket.connect(
          '127.0.0.1',
          port,
          timeout: const Duration(milliseconds: 350),
        );
        await socket.close();
        socket.destroy();
        return true;
      } on SocketException {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    return false;
  }

  /// Repeatedly probes SOCKS5 + HTTPS 204 until end-to-end tunnel traffic
  /// succeeds (since Aether binds its local TCP listener before `socks::serve`
  /// finishes tunnel validation) or the deadline / child exit / cancel fires.
  static Future<int?> waitForSocks5Ready({
    String socksHost = '127.0.0.1',
    required int socksPort,
    required int timeoutMs,
    int perAttemptTimeoutMs = 4500,
    List<String> probeUrls = EndpointConstants.healthProbeUrls,
    bool Function()? isProcessAlive,
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (DateTime.now().isBefore(deadline)) {
      if (isCancelled?.call() == true) return null;
      if (isProcessAlive != null && !isProcessAlive()) return null;
      final remainingMs = deadline.difference(DateTime.now()).inMilliseconds;
      if (remainingMs <= 0) break;

      final latency = await probeViaSocks5(
        socksHost: socksHost,
        socksPort: socksPort,
        probeUrls: probeUrls,
        timeoutMs: remainingMs < perAttemptTimeoutMs
            ? remainingMs
            : perAttemptTimeoutMs,
        isCancelled: isCancelled,
      );
      if (latency != null) {
        return latency;
      }
      if (isCancelled?.call() == true) return null;
      if (isProcessAlive != null && !isProcessAlive()) return null;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }

  static Future<int?> probeViaSocks5({
    String socksHost = '127.0.0.1',
    required int socksPort,
    List<String> probeUrls = EndpointConstants.healthProbeUrls,
    int timeoutMs = EndpointConstants.healthProbeTimeoutMs,
    bool Function()? isCancelled,
  }) async {
    final urls =
        probeUrls.isEmpty ? EndpointConstants.healthProbeUrls : probeUrls;
    final splitMs = timeoutMs ~/ urls.length;
    final minAttemptMs = timeoutMs < 3500 ? timeoutMs : 3500;
    final perAttemptTimeout = Duration(
      milliseconds: splitMs.clamp(minAttemptMs, timeoutMs),
    );

    for (final rawUrl in urls) {
      if (isCancelled?.call() == true) return null;
      final uri = Uri.tryParse(rawUrl);
      if (uri == null || uri.host.isEmpty) continue;
      final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);

      final latency = await _probeSingleUrl(
        socksHost: socksHost,
        socksPort: socksPort,
        targetHost: uri.host,
        targetPort: port,
        targetPath: uri.path.isEmpty ? '/generate_204' : uri.path,
        useTls: uri.scheme == 'https',
        timeout: perAttemptTimeout,
        isCancelled: isCancelled,
      );
      if (latency != null) {
        return latency;
      }
    }
    return null;
  }

  static Future<int?> _probeSingleUrl({
    required String socksHost,
    required int socksPort,
    required String targetHost,
    required int targetPort,
    required String targetPath,
    required bool useTls,
    required Duration timeout,
    bool Function()? isCancelled,
  }) async {
    RawSocket? rawSocket;
    RawSecureSocket? tlsSocket;
    _RawSocketReader? rawReader;
    _RawSocketReader? activeReader;
    final stopwatch = Stopwatch()..start();
    final deadline = DateTime.now().add(timeout);

    Duration remainingTimeout() {
      final rem = deadline.difference(DateTime.now());
      return rem.isNegative ? Duration.zero : rem;
    }

    try {
      rawSocket = await RawSocket.connect(socksHost, socksPort, timeout: timeout);
      if (isCancelled?.call() == true) return null;

      rawReader = _RawSocketReader(rawSocket);

      // SOCKS5 greeting: VER=5, NMETHODS=1, NO AUTH (0x00).
      final greetingSent = await rawReader.writeAll(
        const <int>[0x05, 0x01, 0x00],
        remainingTimeout(),
        isCancelled: isCancelled,
      );
      if (!greetingSent) return null;

      final methodReply = await rawReader.readExact(2, remainingTimeout(),
          isCancelled: isCancelled);
      if (methodReply == null ||
          methodReply[0] != 0x05 ||
          methodReply[1] != 0x00) {
        return null;
      }

      // SOCKS5 CONNECT with domain ATYP=0x03 so DNS stays inside tunnel.
      final hostBytes = utf8.encode(targetHost);
      if (hostBytes.length > 255) return null;
      final connectReq = <int>[
        0x05,
        0x01,
        0x00,
        0x03,
        hostBytes.length,
        ...hostBytes,
        (targetPort >> 8) & 0xFF,
        targetPort & 0xFF,
      ];
      final connectSent = await rawReader.writeAll(
        connectReq,
        remainingTimeout(),
        isCancelled: isCancelled,
      );
      if (!connectSent) return null;

      final connectReplyHead = await rawReader.readExact(4, remainingTimeout(),
          isCancelled: isCancelled);
      if (connectReplyHead == null ||
          connectReplyHead[0] != 0x05 ||
          connectReplyHead[1] != 0x00) {
        return null;
      }

      final addrType = connectReplyHead[3];
      final extraBytes = switch (addrType) {
        0x01 => 4 + 2,
        0x04 => 16 + 2,
        0x03 => null,
        _ => -1,
      };
      if (extraBytes == -1) return null;
      if (extraBytes != null) {
        if (await rawReader.readExact(extraBytes, remainingTimeout(),
                isCancelled: isCancelled) ==
            null) {
          return null;
        }
      } else {
        final lenBuf = await rawReader.readExact(1, remainingTimeout(),
            isCancelled: isCancelled);
        if (lenBuf == null ||
            await rawReader.readExact(lenBuf[0] + 2, remainingTimeout(),
                    isCancelled: isCancelled) ==
                null) {
          return null;
        }
      }

      if (useTls) {
        final sub = rawReader.detachForTlsUpgrade();
        rawReader = null;
        final rem = remainingTimeout();
        if (rem <= Duration.zero || isCancelled?.call() == true) return null;
        tlsSocket = await RawSecureSocket.secure(
          rawSocket,
          subscription: sub,
          host: targetHost,
        ).timeout(rem);
        if (isCancelled?.call() == true) return null;
        activeReader = _RawSocketReader(tlsSocket);
      } else {
        activeReader = rawReader;
      }

      final req = 'GET $targetPath HTTP/1.1\r\n'
          'Host: $targetHost\r\n'
          'User-Agent: AzadiVPN-Probe/1.0\r\n'
          'Connection: close\r\n\r\n';
      final reqSent = await activeReader.writeAll(
        latin1.encode(req),
        remainingTimeout(),
        isCancelled: isCancelled,
      );
      if (!reqSent) return null;

      final line = await activeReader.readStatusLine(
        remainingTimeout(),
        isCancelled: isCancelled,
      );
      if (line == null) return null;
      final statusMatch = RegExp(r'^HTTP/\d\.\d\s+(\d{3})').firstMatch(line);
      if (statusMatch == null) return null;
      final statusCode = int.tryParse(statusMatch.group(1) ?? '');
      if (statusCode == 204 ||
          (statusCode != null && statusCode >= 200 && statusCode < 300)) {
        stopwatch.stop();
        return stopwatch.elapsedMilliseconds < 1
            ? 1
            : stopwatch.elapsedMilliseconds;
      }
      return null;
    } on Object {
      return null;
    } finally {
      stopwatch.stop();
      await activeReader?.dispose();
      await rawReader?.dispose();
      try {
        tlsSocket?.shutdown(SocketDirection.both);
      } on Object {
        // Ignore shutdown errors on closing socket.
      }
      try {
        await tlsSocket?.close();
      } on Object {
        // Ignore close errors.
      }
      try {
        await rawSocket?.close();
      } on Object {
        // Ignore close errors.
      }
    }
  }
}

class _RawSocketReader {
  _RawSocketReader(this._socket) {
    _socket.readEventsEnabled = true;
    _socket.writeEventsEnabled = false;
    _sub = _socket.listen(
      _onEvent,
      onError: (_) {
        _closed = true;
        _notifyWaiters();
      },
      onDone: () {
        _closed = true;
        _notifyWaiters();
      },
      cancelOnError: true,
    );
  }

  final RawSocket _socket;
  late StreamSubscription<RawSocketEvent> _sub;
  final List<int> _buffer = <int>[];
  bool _closed = false;
  bool _detached = false;
  Completer<void>? _eventSignal;

  void _onEvent(RawSocketEvent event) {
    if (event == RawSocketEvent.read) {
      final chunk = _socket.read();
      if (chunk != null && chunk.isNotEmpty) {
        _buffer.addAll(chunk);
      }
      _notifyWaiters();
    } else if (event == RawSocketEvent.write) {
      _socket.writeEventsEnabled = false;
      _notifyWaiters();
    } else if (event == RawSocketEvent.readClosed ||
        event == RawSocketEvent.closed) {
      _closed = true;
      _notifyWaiters();
    }
  }

  void _notifyWaiters() {
    final c = _eventSignal;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
    _eventSignal = null;
  }

  Future<bool> _waitForEvent(Duration timeout) async {
    if (timeout <= Duration.zero) return false;
    final c = _eventSignal ??= Completer<void>();
    try {
      await c.future.timeout(timeout);
      return true;
    } on TimeoutException {
      if (identical(_eventSignal, c)) {
        _eventSignal = null;
      }
      return false;
    }
  }

  Future<bool> writeAll(
    List<int> bytes,
    Duration timeout, {
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(timeout);
    var offset = 0;
    while (offset < bytes.length) {
      if (_closed || isCancelled?.call() == true) return false;
      final written = _socket.write(bytes, offset, bytes.length - offset);
      if (written > 0) {
        offset += written;
        continue;
      }
      final rem = deadline.difference(DateTime.now());
      if (rem <= Duration.zero) return false;
      _socket.writeEventsEnabled = true;
      if (!await _waitForEvent(rem)) return false;
    }
    return true;
  }

  Future<Uint8List?> readExact(
    int count,
    Duration timeout, {
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (_buffer.length < count) {
      final available = _socket.available();
      if (available > 0) {
        final chunk = _socket.read(available);
        if (chunk != null && chunk.isNotEmpty) {
          _buffer.addAll(chunk);
          continue;
        }
      }
      if (_closed || isCancelled?.call() == true) return null;
      final rem = deadline.difference(DateTime.now());
      if (rem <= Duration.zero) return null;
      _socket.readEventsEnabled = true;
      if (!await _waitForEvent(rem)) return null;
    }
    final out = Uint8List.fromList(_buffer.sublist(0, count));
    _buffer.removeRange(0, count);
    return out;
  }

  Future<String?> readStatusLine(
    Duration timeout, {
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      if (isCancelled?.call() == true) return null;
      if (_buffer.isNotEmpty) {
        final text = latin1.decode(_buffer, allowInvalid: true);
        final idx = text.indexOf('\r\n');
        if (idx != -1) {
          return text.substring(0, idx);
        }
        if (_closed) {
          return text.split('\r\n').first;
        }
      } else if (_closed) {
        return null;
      }
      final available = _socket.available();
      if (available > 0) {
        final chunk = _socket.read(available);
        if (chunk != null && chunk.isNotEmpty) {
          _buffer.addAll(chunk);
          continue;
        }
      }
      final rem = deadline.difference(DateTime.now());
      if (rem <= Duration.zero) return null;
      _socket.readEventsEnabled = true;
      if (!await _waitForEvent(rem)) return null;
    }
  }

  StreamSubscription<RawSocketEvent> detachForTlsUpgrade() {
    _detached = true;
    _socket.readEventsEnabled = false;
    _socket.writeEventsEnabled = false;
    return _sub;
  }

  Future<void> dispose() async {
    _notifyWaiters();
    if (!_detached) {
      await _sub.cancel().catchError((Object _) {});
    }
  }
}

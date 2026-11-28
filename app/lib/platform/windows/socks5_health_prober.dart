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
    final perAttemptTimeout = Duration(
      milliseconds: (timeoutMs ~/ urls.length).clamp(2500, timeoutMs),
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
    Socket? rawSocket;
    SecureSocket? tlsSocket;
    final stopwatch = Stopwatch()..start();

    try {
      rawSocket = await Socket.connect(socksHost, socksPort, timeout: timeout);
      if (isCancelled?.call() == true) return null;

      final iterator = StreamIterator<Uint8List>(rawSocket);

      // SOCKS5 greeting: VER=5, NMETHODS=1, NO AUTH (0x00).
      rawSocket.add(const <int>[0x05, 0x01, 0x00]);
      await rawSocket.flush();

      final methodReply = await _readExact(iterator, 2, timeout);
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
      rawSocket.add(connectReq);
      await rawSocket.flush();

      final connectReplyHead = await _readExact(iterator, 4, timeout);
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
        if (await _readExact(iterator, extraBytes, timeout) == null) {
          return null;
        }
      } else {
        final lenBuf = await _readExact(iterator, 1, timeout);
        if (lenBuf == null ||
            await _readExact(iterator, lenBuf[0] + 2, timeout) == null) {
          return null;
        }
      }

      // Detach iterator cleanly before wrapping rawSocket with TLS.
      final leftover = await _detachWithoutClosing(iterator);
      if (leftover.isNotEmpty) {
        // SOCKS5 servers only send HTTP response after our GET request, so empty.
      }

      final Socket activeSocket = useTls
          ? (tlsSocket = await SecureSocket.secure(
              rawSocket,
              host: targetHost,
            ).timeout(timeout))
          : rawSocket;

      final req = 'GET $targetPath HTTP/1.1\r\n'
          'Host: $targetHost\r\n'
          'User-Agent: AzadiVPN-Probe/1.0\r\n'
          'Connection: close\r\n\r\n';
      activeSocket.write(req);
      await activeSocket.flush();

      final line = await _readStatusLine(activeSocket, timeout);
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
      tlsSocket?.destroy();
      rawSocket?.destroy();
    }
  }

  static Future<Uint8List?> _readExact(
    StreamIterator<Uint8List> iterator,
    int count,
    Duration timeout,
  ) async {
    final buffer = BytesBuilder(copy: false);
    final deadline = DateTime.now().add(timeout);
    while (buffer.length < count) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining.isNegative) return null;
      final hasNext = await iterator.moveNext().timeout(remaining);
      if (!hasNext) return null;
      buffer.add(iterator.current);
    }
    return buffer.toBytes().sublist(0, count);
  }

  static Future<List<int>> _detachWithoutClosing(
    StreamIterator<Uint8List> iterator,
  ) async {
    await iterator.cancel();
    return const <int>[];
  }

  static Future<String?> _readStatusLine(
    Socket socket,
    Duration timeout,
  ) async {
    final completer = Completer<String?>();
    final bytes = <int>[];
    late final StreamSubscription<Uint8List> sub;

    sub = socket.listen(
      (chunk) {
        bytes.addAll(chunk);
        final text = latin1.decode(bytes, allowInvalid: true);
        final idx = text.indexOf('\r\n');
        if (idx != -1 && !completer.isCompleted) {
          completer.complete(text.substring(0, idx));
          sub.cancel();
        }
      },
      onError: (_) {
        if (!completer.isCompleted) completer.complete(null);
      },
      onDone: () {
        if (!completer.isCompleted) {
          final text = latin1.decode(bytes, allowInvalid: true);
          completer.complete(text.isEmpty ? null : text.split('\r\n').first);
        }
      },
      cancelOnError: true,
    );

    try {
      return await completer.future.timeout(timeout, onTimeout: () {
        sub.cancel();
        return null;
      });
    } on Object {
      await sub.cancel();
      return null;
    }
  }
}

import 'dart:async';
import 'dart:io';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';

// Accept TCP and drain ClientHello, but never answer the TLS handshake.
class StalledTlsPeer {
  final ServerSocket server;
  final sockets = <Socket>[];
  final disconnected = <Completer<void>>[];
  final clientHello = <Completer<void>>[];
  final accepted = StreamController<int>.broadcast();
  StalledTlsPeer._(this.server) {
    server.listen((socket) {
      final done = Completer<void>();
      sockets.add(socket);
      disconnected.add(done);
      final hello = Completer<void>();
      clientHello.add(hello);
      socket.listen((bytes) {
        if (bytes.isNotEmpty && !hello.isCompleted) hello.complete();
      }, onDone: () {
        if (!done.isCompleted) done.complete();
      }, onError: (Object _) {
        if (!done.isCompleted) done.complete();
      });
      accepted.add(sockets.length);
    });
  }
  static Future<StalledTlsPeer> bind() async => StalledTlsPeer._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
  String get url => 'https://127.0.0.1:${server.port}';
  Future<void> waitFor(int count) async {
    if (sockets.length >= count) return;
    await accepted.stream
        .firstWhere((n) => n >= count)
        .timeout(const Duration(seconds: 2));
  }

  Future<void> dispose() async {
    for (final socket in sockets) {
      socket.destroy();
    }
    await server.close();
    await accepted.close();
  }
}

void main() {
  test('native TLS rejects an untrusted certificate before any POST', () async {
    // Synthetic, public test key only. No trust roots or validation callbacks
    // are changed: the native default context must reject this certificate.
    final context = SecurityContext()
      ..useCertificateChain('test/fixtures/loopback-tls-cert.pem')
      ..usePrivateKey('test/fixtures/loopback-tls-key.pem');
    final server =
        await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, context);
    var applicationConnections = 0;
    final sockets = <SecureSocket>[];
    server.listen((socket) {
      applicationConnections++;
      sockets.add(socket);
      socket.destroy();
    }, onError: (Object _) {});
    final c = SmschiClient(
        apiKey: 'smk_synthetic',
        baseUrl: 'https://localhost:${server.port}',
        timeout: const Duration(seconds: 2));
    try {
      await expectLater(c.sms.send(to: '1234567', body: 'synthetic'),
          throwsA(isA<SmschiNetworkError>()));
      expect(applicationConnections, 0);
    } finally {
      c.close();
      for (final socket in sockets) {
        socket.destroy();
      }
      await server.close();
    }
  });

  test('pending TLS timeout disconnects every native TCP peer', () async {
    final peer = await StalledTlsPeer.bind();
    final c = SmschiClient(
        apiKey: 'smk_synthetic',
        baseUrl: peer.url,
        timeout: const Duration(milliseconds: 100));
    try {
      for (var i = 0; i < 3; i++) {
        await expectLater(c.sms.send(to: '1234567', body: 'synthetic'),
            throwsA(isA<SmschiTimeoutError>()));
      }
      await peer.waitFor(3);
      await Future.wait(peer.disconnected.map((done) => done.future))
          .timeout(const Duration(seconds: 2));
      expect(peer.sockets, hasLength(3));
    } finally {
      c.close();
      await peer.dispose();
    }
  });

  test('client close disconnects a pending TLS handshake', () async {
    final peer = await StalledTlsPeer.bind();
    final c = SmschiClient(
        apiKey: 'smk_synthetic',
        baseUrl: peer.url,
        timeout: const Duration(seconds: 5));
    try {
      final checked = expectLater(c.sms.send(to: '1234567', body: 'synthetic'),
          throwsA(isA<SmschiNetworkError>()));
      await peer.waitFor(1);
      await peer.clientHello.single.future.timeout(const Duration(seconds: 2));
      c.close();
      await checked.timeout(const Duration(seconds: 1));
      await peer.disconnected.single.future.timeout(const Duration(seconds: 2));
    } finally {
      c.close();
      await peer.dispose();
    }
  });

  test('pending TLS timeout leaves a concurrent request connected', () async {
    final peer = await StalledTlsPeer.bind();
    final c = SmschiClient(
        apiKey: 'smk_synthetic',
        baseUrl: peer.url,
        timeout: const Duration(seconds: 5));
    try {
      final first = expectLater(
          c.sms.send(
              to: '1234567',
              body: 'synthetic',
              timeout: const Duration(milliseconds: 100)),
          throwsA(isA<SmschiTimeoutError>()));
      await peer.waitFor(1);
      final second = expectLater(c.sms.send(to: '1234567', body: 'synthetic'),
          throwsA(isA<SmschiNetworkError>()));
      await peer.waitFor(2);
      await peer.clientHello[1].future.timeout(const Duration(seconds: 2));
      await first;
      await peer.disconnected[0].future.timeout(const Duration(seconds: 2));
      expect(peer.disconnected[1].isCompleted, isFalse,
          reason: 'One deadline must not destroy another request connection');
      c.close();
      await second;
      await peer.disconnected[1].future.timeout(const Duration(seconds: 2));
    } finally {
      c.close();
      await peer.dispose();
    }
  });
}

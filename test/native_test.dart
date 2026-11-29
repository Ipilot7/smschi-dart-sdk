import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  test('native redirects never reach target or forward authentication',
      () async {
    final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var targetCalls = 0;
    target.listen((r) async {
      targetCalls++;
      await r.response.close();
    });
    final source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var sourceCalls = 0;
    source.listen((r) async {
      sourceCalls++;
      r.response.statusCode = 302;
      r.response.headers
          .set('location', 'http://127.0.0.1:${target.port}/stolen');
      await r.response.close();
    });
    final c = SmschiClient(
        apiKey: 'smk_native',
        baseUrl: 'http://127.0.0.1:${source.port}',
        maxRetries: 3);
    try {
      await expectLater(c.sims.list(), throwsA(isA<SmschiProtocolError>()));
      expect(sourceCalls, 1);
      expect(targetCalls, 0);
    } finally {
      c.close();
      await source.close(force: true);
      await target.close(force: true);
    }
  });
  test('native lost POST ack submitted exactly once', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var calls = 0;
    server.listen((r) async {
      await r.drain<void>();
      calls++;
      final socket = await r.response.detachSocket(writeHeaders: false);
      socket.destroy();
    });
    final c = SmschiClient(
        apiKey: 'smk_native',
        baseUrl: 'http://127.0.0.1:${server.port}',
        maxRetries: 3);
    try {
      await expectLater(c.sms.send(to: '998901234567', body: 'synthetic'),
          throwsA(isA<SmschiNetworkError>()));
      expect(calls, 1);
    } finally {
      c.close();
      await server.close(force: true);
    }
  });
  test('native timeout aborts socket; no late POST remains active', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final disconnected = Completer<void>();
    Socket? held;
    var calls = 0;
    server.listen((r) async {
      await r.drain<void>();
      calls++;
      held = await r.response.detachSocket(writeHeaders: false);
      held!.listen((_) {}, onDone: () {
        if (!disconnected.isCompleted) disconnected.complete();
      }, onError: (Object _) {
        if (!disconnected.isCompleted) disconnected.complete();
      });
    });
    final c = SmschiClient(
        apiKey: 'smk_native',
        baseUrl: 'http://127.0.0.1:${server.port}',
        timeout: const Duration(milliseconds: 100),
        maxRetries: 3);
    try {
      await expectLater(c.sms.send(to: '998901234567', body: 'synthetic'),
          throwsA(isA<SmschiTimeoutError>()));
      await disconnected.future.timeout(const Duration(seconds: 2));
      expect(calls, 1);
    } finally {
      c.close();
      held?.destroy();
      await server.close(force: true);
    }
  });
  test('native 1MiB response cap and streamed body timeout', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var mode = 0;
    final finished = Completer<void>();
    server.listen((r) async {
      try {
        if (mode == 0) {
          r.response.write('x' * (1024 * 1024 + 1));
          await r.response.close();
        } else {
          r.response.write('[');
          await r.response.flush();
          await finished.future;
          await r.response.close();
        }
      } catch (_) {/* Expected disconnect after abort. */}
    });
    final c = SmschiClient(
        apiKey: 'smk_native',
        baseUrl: 'http://127.0.0.1:${server.port}',
        timeout: const Duration(milliseconds: 250));
    try {
      await expectLater(c.sims.list(), throwsA(isA<SmschiProtocolError>()));
      mode = 1;
      await expectLater(c.sims.list(), throwsA(isA<SmschiTimeoutError>()));
    } finally {
      finished.complete();
      c.close();
      await server.close(force: true);
    }
  });
  test('native public tariffs no API key; subsequent requests and double close',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      expect(r.headers.value('X-API-Key'), isNull);
      r.response.write(jsonEncode({
        'items': [tariff()]
      }));
      await r.response.close();
    });
    final c = SmschiClient(
        apiKey: 'smk_native', baseUrl: 'http://127.0.0.1:${server.port}');
    try {
      expect((await c.tariffs.list()).items.single.id, 't1');
    } finally {
      c.close();
      c.close();
      await server.close(force: true);
    }
  });
  test(
      'invalid utf8, malformed JSON, mismatched ID, response cap rejected safely',
      () async {
    for (final body in [
      [255],
      [123],
      utf8.encode(jsonEncode(message(id: 'other'))),
      List.filled(1024 * 1024 + 1, 32)
    ]) {
      final t = FakeTransport((r) => SmschiResponse(status: 200, body: body));
      final c = client(t, maxRetries: 3);
      try {
        await expectLater(c.sms.get('m1'), throwsA(isA<SmschiProtocolError>()));
        expect(t.requests.length, 1);
      } finally {
        c.close();
      }
    }
  });
  test(
      'closing pending custom transport resolves safely even if its close throws',
      () async {
    final entered = Completer<void>();
    final t = FakeTransport((r) {
      entered.complete();
      return Completer<SmschiResponse>().future;
    })
      ..throwOnClose = true;
    final c = client(t);
    final pending = c.sms.get('m1');
    final checked = expectLater(pending, throwsA(isA<SmschiNetworkError>()));
    await entered.future;
    c.close();
    await checked.timeout(const Duration(milliseconds: 100));
    expect(t.requests.single.cancellation.isCancelled, true);
  });
}

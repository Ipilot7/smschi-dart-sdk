import 'dart:async';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  test('transport cannot inject a raw SDK-looking exception message', () async {
    final t = FakeTransport(
        (r) => throw const SmschiError('RAW', 'smk_private phone body'));
    final c = client(t);
    try {
      await expectLater(
          c.sms.send(to: '1234567', body: 'x'),
          throwsA(isA<SmschiNetworkError>().having(
              (e) => e.toString(), 'safe', isNot(contains('smk_private')))));
    } finally {
      c.close();
    }
  });
  test('maxRetries three means at most four GET attempts', () async {
    final t = FakeTransport((r) => response({}, status: 503));
    final c = client(t, maxRetries: 3);
    try {
      await expectLater(c.sims.list(), throwsA(isA<SmschiApiError>()));
      expect(t.requests.length, 4);
    } finally {
      c.close();
    }
  });
  test('1000 item batch remains one request without chunking', () async {
    final t = FakeTransport((r) => response(
        {'messages': List.generate(1000, (i) => accepted(id: 'm$i'))},
        status: 202));
    final c = client(t, maxRetries: 3);
    try {
      final result = await c.sms.sendBatch(
          List.generate(1000, (i) => SendSmsInput(to: '1234567', body: 'x')));
      expect(result.messages.length, 1000);
      expect(t.requests.length, 1);
    } finally {
      c.close();
    }
  });
  test('malicious upstream messages never enter safe exception diagnostics',
      () async {
    final t = FakeTransport((r) => response({
          'error': {
            'code': 'smk_private phone body\n',
            'message': 'smk_private phone body',
            'details': {'sensitive': true}
          }
        }, status: 400));
    final c = client(t);
    try {
      await expectLater(
          c.sms.get('m1'),
          throwsA(isA<SmschiApiError>()
              .having((e) => e.code, 'safe code', 'HTTP_400')
              .having((e) => e.toString(), 'safe diagnostic',
                  isNot(contains('smk_private')))
              .having((e) => e.details, 'retained sensitive details',
                  {'sensitive': true})));
    } finally {
      c.close();
    }
  });
  test('all endpoints enforce optional per-request timeout', () async {
    for (final operation in <Future<Object?> Function(SmschiClient)>[
      (c) => c.sms.send(
          to: '1234567', body: 'x', timeout: const Duration(milliseconds: 5)),
      (c) => c.sms.sendBatch([SendSmsInput(to: '1234567', body: 'x')],
          timeout: const Duration(milliseconds: 5)),
      (c) => c.sms.get('m1', timeout: const Duration(milliseconds: 5)),
      (c) => c.sims.list(timeout: const Duration(milliseconds: 5)),
      (c) => c.devices.list(timeout: const Duration(milliseconds: 5)),
      (c) => c.tariffs.list(timeout: const Duration(milliseconds: 5)),
    ]) {
      final t = FakeTransport((r) {
        r.cancellation
            .onCancel(() => throw StateError('private cleanup diagnostics'));
        return Completer<SmschiResponse>().future;
      });
      final c = client(t);
      try {
        await expectLater(operation(c), throwsA(isA<SmschiTimeoutError>()));
        expect(t.requests.length, 1);
        expect(t.requests.single.cancellation.isCancelled, true);
      } finally {
        c.close();
      }
    }
  });
  test('wait validation is local and safe', () async {
    final t = FakeTransport((r) => response(message()));
    final c = client(t);
    try {
      await expectLater(c.sms.wait('m1', until: 'queued'), throwsArgumentError);
      await expectLater(
          c.sms.wait('m1', pollInterval: Duration.zero), throwsArgumentError);
      await expectLater(
          c.sms.wait('m1', timeout: Duration.zero), throwsArgumentError);
      expect(t.requests, isEmpty);
    } finally {
      c.close();
    }
  });
}

import 'dart:async';
import 'dart:io';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  for (final status in [429, 500, 502, 503, 504]) {
    test('GET retries $status with opt-in', () async {
      var calls = 0;
      final t = FakeTransport((r) => ++calls == 1
          ? response({
              'error': {'code': 'TRANSIENT'}
            }, status: status)
          : response(message()));
      final c = client(t, maxRetries: 3);
      try {
        expect((await c.sms.get('m1')).id, 'm1');
        expect(calls, 2);
      } finally {
        c.close();
      }
    });
    test('POST never retries $status', () async {
      final t = FakeTransport((r) => response({
            'error': {'code': 'TRANSIENT'}
          }, status: status));
      final c = client(t, maxRetries: 3);
      try {
        await expectLater(c.sms.send(to: '998901234567', body: 'x'),
            throwsA(isA<SmschiApiError>()));
        expect(t.requests.length, 1);
      } finally {
        c.close();
      }
    });
  }
  test('GET retries a network failure but default is no retries', () async {
    var calls = 0;
    final t = FakeTransport((r) {
      if (++calls == 1) throw StateError('secret');
      return response(message());
    });
    final c = client(t, maxRetries: 1);
    try {
      await c.sms.get('m1');
      expect(calls, 2);
    } finally {
      c.close();
    }
    final t2 = FakeTransport((r) => throw StateError('secret'));
    final c2 = client(t2);
    try {
      await expectLater(c2.sms.get('m1'), throwsA(isA<SmschiNetworkError>()));
      expect(t2.requests.length, 1);
    } finally {
      c2.close();
    }
  });
  test('huge overflowing Retry-After forbids early retry and is non-null',
      () async {
    final t = FakeTransport((r) => response(
        {
          'error': {
            'code': 'LIMIT',
            'details': {'sensitive': 'not for logs'}
          }
        },
        status: 429,
        headers: {
          'Retry-After': '9' * 500,
          'X-RateLimit-Limit': '120',
          'X-RateLimit-Remaining': '0'
        }));
    final c = client(t, maxRetries: 3);
    try {
      await expectLater(
          c.sms.get('m1'),
          throwsA(isA<SmschiApiError>()
              .having((e) => e.retryAfter, 'retryAfter', isNotNull)
              .having((e) => e.rateLimit.limit, 'limit', 120)
              .having((e) => e.toString(), 'safe message',
                  isNot(contains('sensitive')))));
      expect(t.requests.length, 1);
    } finally {
      c.close();
    }
  });
  test('exponential backoff is bounded by one monotonic deadline', () async {
    final starts = <Duration>[];
    final watch = Stopwatch()..start();
    final t = FakeTransport((r) {
      starts.add(watch.elapsed);
      return response({}, status: 503);
    });
    final c = client(t,
        maxRetries: 3,
        timeout: const Duration(milliseconds: 200),
        retryDelay: const Duration(milliseconds: 30));
    try {
      await expectLater(c.sms.get('m1'), throwsA(isA<SmschiApiError>()));
      expect(starts.length, 3);
      expect((starts[1] - starts[0]).inMilliseconds, greaterThanOrEqualTo(25));
      expect((starts[2] - starts[1]).inMilliseconds, greaterThanOrEqualTo(55));
    } finally {
      c.close();
    }
  });
  test('numeric and HTTP-date Retry-After honored', () async {
    for (final retryAfter in [
      '0.025',
      HttpDate.format(DateTime.now().add(const Duration(hours: 1)))
    ]) {
      final t = FakeTransport((r) =>
          response({}, status: 503, headers: {'Retry-After': retryAfter}));
      final c =
          client(t, maxRetries: 1, timeout: const Duration(milliseconds: 100));
      final w = Stopwatch()..start();
      try {
        await expectLater(c.sms.get('m1'), throwsA(isA<SmschiApiError>()));
        if (retryAfter == '0.025') {
          expect(t.requests.length, 2);
          expect(w.elapsedMilliseconds, greaterThanOrEqualTo(24));
        } else {
          expect(t.requests.length, 1);
        }
      } finally {
        c.close();
      }
    }
  });
  test('sync-blocked success after deadline is timeout', () async {
    final t = FakeTransport((r) {
      sleep(const Duration(milliseconds: 30));
      return response(message());
    });
    final c = client(t, timeout: const Duration(milliseconds: 10));
    try {
      await expectLater(c.sms.get('m1'), throwsA(isA<SmschiTimeoutError>()));
    } finally {
      c.close();
    }
  });
  test('POST lost acknowledgement exactly one call, error safe', () async {
    var submitted = 0;
    final t = FakeTransport((r) {
      submitted++;
      throw StateError('smk_secret phone body');
    });
    final c = client(t, maxRetries: 3);
    try {
      await expectLater(
          c.sms.send(to: '998901234567', body: 'sensitive'),
          throwsA(isA<SmschiNetworkError>().having(
              (e) => e.toString(), 'safe', isNot(contains('smk_secret')))));
      expect(submitted, 1);
    } finally {
      c.close();
    }
  });
  test('timeout signals custom transport cancellation and does not retry POST',
      () async {
    final t = FakeTransport((r) => Completer<SmschiResponse>().future);
    final c =
        client(t, maxRetries: 3, timeout: const Duration(milliseconds: 10));
    try {
      await expectLater(c.sms.send(to: '998901234567', body: 'x'),
          throwsA(isA<SmschiTimeoutError>()));
      expect(t.requests.single.cancellation.isCancelled, true);
    } finally {
      c.close();
    }
  });
  test('GET protocol and 400 errors never retry', () async {
    for (final status in [200, 301, 400, 401, 403, 404, 501]) {
      final t = FakeTransport((r) => response({}, status: status));
      final c = client(t, maxRetries: 3);
      try {
        await expectLater(c.sms.get('m1'), throwsA(isA<SmschiError>()));
        expect(t.requests.length, 1);
      } finally {
        c.close();
      }
    }
  });
}

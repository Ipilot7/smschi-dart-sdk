import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  for (final entry in {'0.0009': 900, '0.0259': 25900}.entries) {
    test('actual GET retry honors fractional Retry-After ${entry.key}',
        () async {
      final intervals = <int>[];
      for (var trial = 0; trial < 30; trial++) {
        final clock = Stopwatch()..start();
        final starts = <int>[];
        final t = FakeTransport((r) {
          starts.add(clock.elapsedMicroseconds);
          return starts.length == 1
              ? response({}, status: 429, headers: {'Retry-After': entry.key})
              : response([]);
        });
        final c = client(t, maxRetries: 1);
        try {
          await c.sims.list();
          expect(starts, hasLength(2));
          intervals.add(starts[1] - starts[0]);
        } finally {
          c.close();
          clock.stop();
        }
      }
      print(
          'Retry-After ${entry.key}: minimum=${intervals.reduce((a, b) => a < b ? a : b)}us; '
          'required=${entry.value}us; samples=$intervals');
      expect(intervals, everyElement(greaterThanOrEqualTo(entry.value)),
          reason: 'Actual request-start intervals in microseconds: $intervals');
    });
  }
  for (final entry in {
    '1.00000000000000000000001': 1000001,
    '0.${'0' * 400}1': 1,
    '9' * 500: 9007199254740991,
    '0000000000000000000000.025': 25000
  }.entries) {
    test(
        'Retry-After rounds positive decimal upward without float loss ${entry.value}',
        () async {
      final t = FakeTransport((r) =>
          response({}, status: 429, headers: {'Retry-After': entry.key}));
      final c = client(t);
      try {
        await expectLater(
            c.sms.get('m1'),
            throwsA(isA<SmschiApiError>().having(
                (e) => e.retryAfter?.inMicroseconds,
                'microseconds',
                entry.value)));
      } finally {
        c.close();
      }
    });
  }
}

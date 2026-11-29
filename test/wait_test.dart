import 'dart:io';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  test('wait queued dispatched sent delivered are distinct; failed returned',
      () async {
    for (final until in ['sent', 'delivered']) {
      final statuses = ['queued', 'dispatched', 'sent', 'delivered'];
      var i = 0;
      final t = FakeTransport((r) => response(message(status: statuses[i++])));
      final c = client(t);
      try {
        final m = await c.sms.wait('m1',
            until: until, pollInterval: const Duration(milliseconds: 1));
        expect(m.status, until);
        expect(i, until == 'sent' ? 3 : 4);
      } finally {
        c.close();
      }
    }
    final t = FakeTransport((r) => response(message(status: 'failed')));
    final c = client(t);
    try {
      expect((await c.sms.wait('m1')).status, 'failed');
      expect(t.requests.length, 1);
    } finally {
      c.close();
    }
  });
  test('wait overall timeout bounds polling interval', () async {
    final t = FakeTransport((r) => response(message(status: 'queued')));
    final c = client(t);
    final w = Stopwatch()..start();
    try {
      await expectLater(
          c.sms.wait('m1',
              pollInterval: const Duration(seconds: 10),
              timeout: const Duration(milliseconds: 20)),
          throwsA(isA<SmschiTimeoutError>()));
      expect(w.elapsedMilliseconds, lessThan(500));
    } finally {
      c.close();
    }
  });
  test('wait never accepts terminal result after overall deadline', () async {
    final t = FakeTransport((r) {
      sleep(const Duration(milliseconds: 30));
      return response(message(status: 'delivered'));
    });
    final c = client(t);
    try {
      await expectLater(
          c.sms.wait('m1', timeout: const Duration(milliseconds: 10)),
          throwsA(isA<SmschiTimeoutError>()));
    } finally {
      c.close();
    }
  });
}

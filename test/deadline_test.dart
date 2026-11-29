import 'dart:io';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

// Deterministically blocks JSON serialization, not the transport or timers.
class _SlowJsonBody {
  String toJson() {
    sleep(const Duration(milliseconds: 30));
    return 'x';
  }
}

class _SlowInput extends SendSmsInput {
  _SlowInput() : super(to: '1234567', body: 'x');
  @override
  Map<String, Object?> toJson() => {'to': to, 'body': _SlowJsonBody()};
}

void main() {
  test('synchronous serialization cannot start a POST after deadline',
      () async {
    final t = FakeTransport((r) => response({
          'messages': [accepted()]
        }, status: 202));
    final c = client(t, timeout: const Duration(milliseconds: 10));
    try {
      await expectLater(
          c.sms.sendBatch([_SlowInput()]), throwsA(isA<SmschiTimeoutError>()));
      expect(t.requests, isEmpty);
    } finally {
      c.close();
    }
  });
}

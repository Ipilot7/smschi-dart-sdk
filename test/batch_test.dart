import 'dart:convert';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  test('batch snapshots mutable input before network awaits', () async {
    final inputs = [SendSmsInput(to: '1234567', body: 'x')];
    final t = FakeTransport((r) {
      inputs.clear();
      return response({
        'messages': [accepted()]
      }, status: 202);
    });
    final c = client(t);
    try {
      expect((await c.sms.sendBatch(inputs)).messages.length, 1);
    } finally {
      c.close();
    }
  });
  test('batch is one POST with exact count and unique receipts', () async {
    final t = FakeTransport((r) {
      expect(jsonDecode(utf8.decode(r.body!)), {
        'messages': [
          {'to': '998901234567', 'body': 'one'},
          {'to': '998901234568', 'body': 'two'}
        ]
      });
      return response({
        'messages': [accepted(id: 'm1'), accepted(id: 'm2')]
      }, status: 202);
    });
    final c = client(t, maxRetries: 3);
    try {
      final result = await c.sms.sendBatch([
        SendSmsInput(to: '998901234567', body: 'one'),
        SendSmsInput(to: '998901234568', body: 'two')
      ]);
      expect(result.messages.length, 2);
      expect(t.requests.length, 1);
    } finally {
      c.close();
    }
  });
}

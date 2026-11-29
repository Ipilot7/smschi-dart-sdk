import 'dart:convert';
import 'dart:io';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';

Map<String, Object?> receipt() => {
      'id': 'm1',
      'to': '+998901234567',
      'status': 'queued',
      'simId': null,
      'deviceId': null
    };

void main() {
  test('single native POST preserves input and returns accepted typed data',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var calls = 0;
    server.listen((request) async {
      calls++;
      expect(request.method, 'POST');
      expect(request.uri.path, '/prefix/api/v1/sms');
      expect(request.headers.value('X-API-Key'), 'smk_localtest');
      final data = jsonDecode(await utf8.decoder.bind(request).join());
      expect(data, {
        'to': '+998 (90) 123-45-67',
        'body': 'hello',
        'from': '+998901234567'
      });
      request.response.statusCode = 202;
      request.response.write(jsonEncode({
        'messages': [receipt()]
      }));
      await request.response.close();
    });
    SmschiClient? client;
    try {
      client = SmschiClient(
          apiKey: 'smk_localtest',
          baseUrl: 'http://127.0.0.1:${server.port}/prefix');
      final response = await client.sms.send(
          to: '+998 (90) 123-45-67',
          body: 'hello',
          fromNumber: '+998901234567');
      expect(response.messages.single.id, 'm1');
      expect(response.messages.single.status, 'queued');
      expect(calls, 1);
    } finally {
      if (client != null) client.close();
      await server.close(force: true);
    }
  });
  test('constructor rejects a trailing newline in API key', () {
    expect(() => SmschiClient(apiKey: 'smk_test\n'), throwsArgumentError);
  });
}

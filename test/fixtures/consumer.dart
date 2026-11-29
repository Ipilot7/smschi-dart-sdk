import 'dart:convert';
import 'dart:io';
import 'package:smschi_sdk/smschi_sdk.dart';
import '../helpers.dart' as fixture;

// Standalone compile/run consumer. Only a synthetic loopback server is used.
Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var posts = 0;
  server.listen((request) async {
    final path = request.uri.path;
    Object response;
    if (request.method == 'POST') {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      final count =
          body['messages'] is List ? (body['messages'] as List).length : 1;
      posts++;
      response = {
        'messages':
            List.generate(count, (i) => fixture.accepted(id: 'm${i + 1}'))
      };
      request.response.statusCode = 202;
    } else {
      response = switch (path) {
        '/api/v1/sims' => [fixture.sim()],
        '/api/v1/devices' => [fixture.device()],
        '/api/v1/tariffs' => {
            'items': [fixture.tariff()]
          },
        _ => fixture.message(),
      };
    }
    request.response.write(jsonEncode(response));
    await request.response.close();
  });
  final client = SmschiClient(
      apiKey: 'smk_compile_consumer_synthetic',
      baseUrl: 'http://127.0.0.1:${server.port}');
  try {
    final SendSmsResponse single =
        await client.sms.send(to: '1234567', body: 'synthetic');
    final SendSmsResponse batch = await client.sms
        .sendBatch([SendSmsInput(to: '1234567', body: 'synthetic')]);
    final SmsMessage message = await client.sms.get(single.messages.single.id);
    final SmsMessage terminal =
        await client.sms.wait(message.id, until: 'sent');
    final List<Sim> sims = await client.sims.list();
    final List<Device> devices = await client.devices.list();
    final TariffListResponse tariffs = await client.tariffs.list();
    if (posts != 2 ||
        batch.messages.length != 1 ||
        terminal.status != 'sent' ||
        sims.single.usage.day != 2 ||
        devices.single.battery != 100 ||
        tariffs.items.single.maxPhones != 1)
      throw StateError('Consumer contract mismatch');
    stdout.writeln(
        'consumer OK: 2 loopback POSTs; get/wait/sims/devices/tariffs typed and verified; no remote SMS');
  } finally {
    client.close();
    await server.close(force: true);
  }
}

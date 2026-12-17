import 'dart:convert';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  test('healthCheck checks credentials with a versioned base and no SIMs',
      () async {
    final fake = FakeTransport((_) => response([]));
    final sdk = SmschiClient(
        apiKey: 'smk_test',
        baseUrl: 'https://example.org/p/api/v1///',
        transport: fake);
    addTearDown(sdk.close);
    expect(await sdk.healthCheck(), isTrue);
    final req = fake.requests.single;
    expect(req.uri.toString(), 'https://example.org/p/api/v1/sims');
    expect(req.method, 'GET');
    expect(req.headers['X-API-Key'], 'smk_test');
    expect(req.headers['User-Agent'], startsWith('SMSchi-Dart/'));
  });

  test('healthCheck propagates Cloudflare errors', () async {
    final sdk = client(FakeTransport((_) =>
        SmschiResponse(status: 403, body: utf8.encode('error code: 1010\n'))));
    addTearDown(sdk.close);
    await expectLater(
        sdk.healthCheck(),
        throwsA(isA<SmschiApiError>()
            .having((e) => e.code, 'code', 'CLOUDFLARE_1010')
            .having((e) => e.status, 'status', 403)));
  });
}

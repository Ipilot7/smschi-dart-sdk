import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  test('full message GET provides complete typed fields and unknown raw JSON',
      () async {
    final data = {...message(), 'futureField': 42};
    final t = FakeTransport((r) => response(data));
    final c = client(t);
    try {
      final m = await c.sms.get('m1');
      expect(m.id, 'm1');
      expect(m.body, 'test');
      expect(m.attempts, isA<int>());
      expect(m.parts, 1);
      expect(m.source, 'api');
      expect(m.createdAt, isA<String>());
      expect(m.rawJson['futureField'], 42);
    } finally {
      c.close();
    }
  });
  for (final route in ['sms', 'sims', 'devices', 'tariffs']) {
    final fixture = switch (route) {
      'sms' => message(),
      'sims' => sim(),
      'devices' => device(),
      _ => tariff()
    };
    for (final key in fixture.keys) {
      test('$route requires field $key even when nullable', () async {
        final data = {...fixture}..remove(key);
        final t = FakeTransport((r) => response(switch (route) {
              'sms' => data,
              'tariffs' => {
                  'items': [data]
                },
              _ => [data]
            }));
        final c = client(t);
        try {
          await expectLater(() async {
            switch (route) {
              case 'sms':
                await c.sms.get('m1');
              case 'sims':
                await c.sims.list();
              case 'devices':
                await c.devices.list();
              default:
                await c.tariffs.list();
            }
          }, throwsA(isA<SmschiProtocolError>()));
        } finally {
          c.close();
        }
      });
    }
  }
  test('lists decode nested complete DTOs and tariffs are public', () async {
    final t = FakeTransport((r) => response(switch (r.uri.path) {
          '/api/v1/sims' => [sim()],
          '/api/v1/devices' => [device()],
          _ => {
              'items': [tariff()]
            }
        }));
    final c = client(t);
    try {
      final s = (await c.sims.list()).single;
      expect(s.usage.hour, 1);
      expect(s.hourlyLimit, isA<int>());
      final d = (await c.devices.list()).single;
      expect(d.battery, 100);
      expect(d.sims.single.id, 's1');
      final p = (await c.tariffs.list()).items.single;
      expect(p.price, isA<int>());
      expect(p.name.ru, 'test');
      expect(p.sortOrder, -1);
      expect(t.requests.last.headers.containsKey('X-API-Key'), false);
    } finally {
      c.close();
    }
  });
}

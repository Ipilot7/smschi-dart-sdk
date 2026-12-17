import 'dart:convert';
import 'package:smschi_sdk/smschi_sdk.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  for (final key in [
    '',
    'smk_',
    'smk_a\n',
    'smk_a\r',
    'smk_a\t',
    'smk_a ',
    ' smk_a',
    'smk_a\u007f',
    'smk_я',
    'xsmk_a'
  ]) {
    test('reject API key case ${key.codeUnits}', () {
      expect(() => SmschiClient(apiKey: key), throwsArgumentError);
    });
  }
  for (final url in [
    'http://example.com',
    'ftp://localhost',
    'https://x/?q=1',
    'https://x/#f',
    'https://u:p@x',
    'https://@x',
    'https://x/\n',
    'https://x\\y',
    'https://x/api/v1/api/v1',
    'https://x/p/api/v1/api/v1/',
    'https://x:bad',
    'https://x:99999999999999999999999',
    'not a URL'
  ]) {
    test('reject unsafe URL case ${url.codeUnits}', () {
      expect(() => SmschiClient(apiKey: 'smk_local', baseUrl: url),
          throwsA(anyOf(isA<ArgumentError>(), isA<FormatException>())));
    });
  }
  for (final invalid in [0, -1, 4]) {
    if (invalid == 0) continue;
    test('retry limit $invalid invalid', () {
      expect(() => SmschiClient(apiKey: 'smk_local', maxRetries: invalid),
          throwsArgumentError);
    });
  }
  test('configuration durations reject unsupported ranges', () {
    expect(() => SmschiClient(apiKey: 'smk_x', timeout: Duration.zero),
        throwsArgumentError);
    expect(
        () => SmschiClient(
            apiKey: 'smk_x', retryDelay: const Duration(seconds: 61)),
        throwsArgumentError);
    expect(
        () => SmschiClient(
            apiKey: 'smk_x', retryDelay: const Duration(microseconds: -1)),
        throwsArgumentError);
  });
  test('URL validation error messages never echo invalid value', () {
    const secret = 'https://smk_secret:phone@host:bad/body';
    try {
      SmschiClient(apiKey: 'smk_synthetic', baseUrl: secret);
      fail('expected');
    } catch (e) {
      expect(e.toString(), isNot(contains('smk_secret')));
    }
  });
  test('UTF16 body exact boundary and phones formatting original preserved',
      () {
    expect(
        SendSmsInput(to: '+998 (90) 123-45-67', body: '😀' * 800).body.length,
        1600);
    expect(() => SendSmsInput(to: '998901234567', body: '😀' * 801),
        throwsArgumentError);
    for (final body in ['', 'a' * 1601]) {
      expect(() => SendSmsInput(to: '998901234567', body: body),
          throwsArgumentError);
    }
    for (final to in ['123456', '1' * 16, '１２３４５６７', '123a4567', '++1234567']) {
      expect(() => SendSmsInput(to: to, body: 'x'), throwsArgumentError);
    }
    expect(() => SendSmsInput(to: '1234567', body: 'x', simId: ''),
        throwsArgumentError);
    expect(() => SendSmsInput(to: '1234567', body: 'x', deviceId: ''),
        throwsArgumentError);
    expect(() => SendSmsInput(to: '1234567', body: 'x', fromNumber: 'x'),
        throwsArgumentError);
  });
  test(
      'batch bounds and malformed receipt count duplicate and required nullable',
      () async {
    final input = SendSmsInput(to: '1234567', body: 'x');
    for (final rows in [[], List.filled(1001, input)]) {
      final t = FakeTransport((r) => response({}));
      final c = client(t);
      try {
        await expectLater(
            c.sms.sendBatch(rows.cast<SendSmsInput>()), throwsArgumentError);
        expect(t.requests, isEmpty);
      } finally {
        c.close();
      }
    }
    for (final data in [
      {'messages': []},
      {
        'messages': [accepted(), accepted()]
      },
      {
        'messages': [
          {...accepted()}..remove('simId')
        ]
      }
    ]) {
      final t = FakeTransport((r) => response(data));
      final c = client(t);
      try {
        await expectLater(c.sms.send(to: '1234567', body: 'x'),
            throwsA(isA<SmschiProtocolError>()));
        expect(t.requests.length, 1);
      } finally {
        c.close();
      }
    }
    expect(
        () => SendSmsResponse.fromJson({
              'messages': [accepted(), accepted()]
            }, expectedCount: 2),
        throwsA(isA<SmschiProtocolError>()));
  });
  test(
      'identifier encoded as one path segment, prefixes preserved and empty dots rejected',
      () async {
    const id = 'a/b?c#d %é';
    final t = FakeTransport((r) {
      expect(r.uri.pathSegments.last, id);
      expect(r.uri.pathSegments.take(3), ['prefix', 'api', 'v1']);
      return response(message(id: id));
    });
    final c = SmschiClient(
        apiKey: 'smk_x',
        baseUrl: 'https://example.invalid/prefix/',
        transport: t);
    try {
      await c.sms.get(id);
      for (final id in ['', '.', '..']) {
        await expectLater(c.sms.get(id), throwsArgumentError);
      }
      expect(t.requests.length, 1);
    } finally {
      c.close();
    }
  });
  for (final value in [true, 1.5, -1, 9007199254740992, null, '1']) {
    test('invalid integer DTO ${jsonEncode(value)} rejected', () {
      expect(() => SmsMessage.fromJson({...message(), 'attempts': value}),
          throwsA(isA<SmschiProtocolError>()));
    });
  }
  test('int-valued doubles normalize; nonfinite and unsafe integers rejected',
      () {
    expect(SmsMessage.fromJson(message()).attempts, isA<int>());
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity
    ]) {
      expect(() => SmsMessage.fromJson({...message(), 'attempts': value}),
          throwsA(isA<SmschiProtocolError>()));
    }
    expect(() => Device.fromJson({...device(), 'battery': 101}),
        throwsA(isA<SmschiProtocolError>()));
    expect(() => Tariff.fromJson({...tariff(), 'maxPhones': 0}),
        throwsA(isA<SmschiProtocolError>()));
    expect(() => Tariff.fromJson({...tariff(), 'sortOrder': -9007199254740992}),
        throwsA(isA<SmschiProtocolError>()));
  });
  test('all complete DTO fields reject incorrect types', () {
    for (final pair in <(Map<String, Object?>, void Function(Object?))>[
      (message(), (v) => SmsMessage.fromJson(v)),
      (sim(), (v) => Sim.fromJson(v)),
      (device(), (v) => Device.fromJson(v)),
      (tariff(), (v) => Tariff.fromJson(v))
    ]) {
      for (final key in pair.$1.keys) {
        expect(() => pair.$2({...pair.$1, key: key == 'sims' ? {} : []}),
            throwsA(isA<SmschiProtocolError>()),
            reason: key);
      }
    }
    expect(
        () => Sim.fromJson({
              ...sim(),
              'usage': {'hour': 1}
            }),
        throwsA(isA<SmschiProtocolError>()));
    expect(
        () => Tariff.fromJson({
              ...tariff(),
              'name': {'ru': 'x'}
            }),
        throwsA(isA<SmschiProtocolError>()));
    expect(() => SmsMessage.fromJson({...message(), 'status': 'new'}),
        throwsA(isA<SmschiProtocolError>()));
    expect(() => SmsMessage.fromJson({...message(), 'source': 'login'}),
        throwsA(isA<SmschiProtocolError>()));
  });
  test('client close is idempotent and suppresses cleanup diagnostics',
      () async {
    final t = FakeTransport((r) => throw StateError('sensitive upstream'))
      ..throwOnClose = true;
    final c = client(t);
    try {
      await expectLater(c.sms.send(to: '1234567', body: 'x'),
          throwsA(isA<SmschiNetworkError>()));
    } finally {
      c.close();
      c.close();
    }
    expect(t.closed, true);
    await expectLater(c.sims.list(), throwsA(isA<SmschiNetworkError>()));
    expect(t.requests.length, 1);
  });
}

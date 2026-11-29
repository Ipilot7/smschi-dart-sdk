import 'dart:convert';
import 'dart:async';
import 'package:smschi_sdk/smschi_sdk.dart';

Map<String, Object?> accepted({String id = 'm1', String status = 'queued'}) => {
      'id': id,
      'to': '+998901234567',
      'status': status,
      'simId': null,
      'deviceId': null
    };
Map<String, Object?> message({String id = 'm1', String status = 'sent'}) => {
      ...accepted(id: id, status: status),
      'body': 'test',
      'source': 'api',
      'simPhoneNumber': null,
      'requestedSimId': null,
      'requestedDeviceId': null,
      'requestedFrom': null,
      'apiKeyId': null,
      'attempts': 1.0,
      'error': null,
      'lastError': null,
      'parts': 1.0,
      'createdAt': '2026-01-01T00:00:00Z',
      'dispatchedAt': null,
      'sentAt': null,
      'deliveredAt': null,
      'failedAt': null
    };
Map<String, Object?> sim() => {
      'id': 's1',
      'phoneNumber': null,
      'carrier': 'test',
      'label': null,
      'deviceId': 'd1',
      'deviceName': 'device',
      'online': true,
      'enabled': true,
      'available': true,
      'hourlyLimit': 100.0,
      'dailyLimit': 1000.0,
      'usage': {'hour': 1.0, 'day': 2.0}
    };
Map<String, Object?> device() => {
      'id': 'd1',
      'name': 'device',
      'status': 'online',
      'battery': 100.0,
      'sims': [sim()]
    };
Map<String, Object?> tariff() => {
      'id': 't1',
      'code': 'TEST',
      'name': {'uz': 'test', 'ru': 'test'},
      'description': {'uz': 'test', 'ru': 'test'},
      'price': 1.0,
      'durationDays': 30.0,
      'includedSegments': 100.0,
      'maxPhones': 1.0,
      'overageRate': 1.0,
      'sortOrder': -1.0,
      'isTrial': false,
      'isPayg': false
    };
SmschiResponse response(Object? value,
        {int status = 200, Map<String, String> headers = const {}}) =>
    SmschiResponse(
        status: status, headers: headers, body: utf8.encode(jsonEncode(value)));

class FakeTransport implements SmschiTransport {
  final FutureOr<SmschiResponse> Function(SmschiRequest) handler;
  final List<SmschiRequest> requests = [];
  bool closed = false;
  bool throwOnClose = false;
  FakeTransport(this.handler);
  @override
  Future<SmschiResponse> send(SmschiRequest request) async {
    requests.add(request);
    return await handler(request);
  }

  @override
  void close() {
    closed = true;
    if (throwOnClose) throw StateError('secret upstream diagnostics');
  }
}

SmschiClient client(FakeTransport transport,
        {Duration timeout = const Duration(seconds: 2),
        int maxRetries = 0,
        Duration retryDelay = Duration.zero}) =>
    SmschiClient(
        apiKey: 'smk_synthetic',
        transport: transport,
        timeout: timeout,
        maxRetries: maxRetries,
        retryDelay: retryDelay);

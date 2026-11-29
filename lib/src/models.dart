part of '../smschi_sdk.dart';

Map<String, Object?> _object(Object? value) {
  if (value is! Map<String, Object?>) throw const SmschiProtocolError();
  return value;
}

String _text(Map<String, Object?> j, String key, {bool nonempty = false}) {
  final v = j[key];
  if (v is! String || nonempty && v.isEmpty) throw const SmschiProtocolError();
  return v;
}

String? _nullableText(Map<String, Object?> j, String key) {
  if (!j.containsKey(key)) throw const SmschiProtocolError();
  final v = j[key];
  if (v != null && v is! String) throw const SmschiProtocolError();
  return v as String?;
}

String _choice(Map<String, Object?> j, String key, List<String> values) {
  final v = _text(j, key);
  if (!values.contains(v)) throw const SmschiProtocolError();
  return v;
}

List<T> _list<T>(Object? value, T Function(Object?) parse) {
  if (value is! List) throw const SmschiProtocolError();
  return List<T>.unmodifiable(value.map(parse));
}

/// Validated send input. Original phone formatting is preserved on the wire.
class SendSmsInput {
  final String to, body;
  final String? simId, deviceId, fromNumber;
  SendSmsInput(
      {required this.to,
      required this.body,
      this.simId,
      this.deviceId,
      this.fromNumber}) {
    if (!_phone(to) ||
        body.isEmpty ||
        body.length > 1600 ||
        simId != null && simId!.isEmpty ||
        deviceId != null && deviceId!.isEmpty ||
        fromNumber != null && !_phone(fromNumber!)) _argument();
  }
  Map<String, Object?> toJson() => {
        'to': to,
        'body': body,
        if (simId != null) 'simId': simId,
        if (deviceId != null) 'deviceId': deviceId,
        if (fromNumber != null) 'from': fromNumber
      };
}

class AcceptedMessage {
  final String id, to, status;
  final String? simId, deviceId;

  /// Sensitive response including unknown fields; never log indiscriminately.
  final Map<String, Object?> rawJson;
  AcceptedMessage.fromJson(Object? value) : this._(_object(value));
  AcceptedMessage._(Map<String, Object?> j)
      : id = _text(j, 'id', nonempty: true),
        to = _text(j, 'to'),
        status = _choice(j, 'status',
            ['queued', 'dispatched', 'sent', 'delivered', 'failed']),
        simId = _nullableText(j, 'simId'),
        deviceId = _nullableText(j, 'deviceId'),
        rawJson = Map.unmodifiable(j);
}

class SendSmsResponse {
  final List<AcceptedMessage> messages;
  final Map<String, Object?> rawJson;
  SendSmsResponse.fromJson(Object? value, {int? expectedCount})
      : this._(_object(value), expectedCount);
  SendSmsResponse._(Map<String, Object?> j, int? count)
      : messages = _list(j['messages'], AcceptedMessage.fromJson),
        rawJson = Map.unmodifiable(j) {
    if (count != null && messages.length != count ||
        messages.map((m) => m.id).toSet().length != messages.length)
      throw const SmschiProtocolError();
  }
}

const int _maxSafeInteger = 9007199254740991;
int _integer(Map<String, Object?> j, String key,
    {int min = 0, int max = _maxSafeInteger}) {
  final v = j[key];
  if (v is! num ||
      !v.isFinite ||
      v < min ||
      v > max ||
      v != v.truncateToDouble()) throw const SmschiProtocolError();
  return v.toInt();
}

int? _nullableInteger(Map<String, Object?> j, String key,
    {int max = _maxSafeInteger}) {
  if (!j.containsKey(key)) throw const SmschiProtocolError();
  return j[key] == null ? null : _integer(j, key, max: max);
}

bool _boolean(Map<String, Object?> j, String key) {
  final v = j[key];
  if (v is! bool) throw const SmschiProtocolError();
  return v;
}

class SmsMessage extends AcceptedMessage {
  final String body;
  final String source;
  final String? simPhoneNumber;
  final String? requestedSimId;
  final String? requestedDeviceId;
  final String? requestedFrom;
  final String? apiKeyId;
  final String? error;
  final String? lastError;
  final int attempts;
  final int? parts;
  final String createdAt;
  final String? dispatchedAt;
  final String? sentAt;
  final String? deliveredAt;
  final String? failedAt;
  SmsMessage.fromJson(Object? value) : this._(_object(value));
  SmsMessage._(Map<String, Object?> j)
      : body = _text(j, 'body'),
        source = _choice(j, 'source', ['dashboard', 'api', 'autoreply']),
        simPhoneNumber = _nullableText(j, 'simPhoneNumber'),
        requestedSimId = _nullableText(j, 'requestedSimId'),
        requestedDeviceId = _nullableText(j, 'requestedDeviceId'),
        requestedFrom = _nullableText(j, 'requestedFrom'),
        apiKeyId = _nullableText(j, 'apiKeyId'),
        error = _nullableText(j, 'error'),
        lastError = _nullableText(j, 'lastError'),
        attempts = _integer(j, 'attempts'),
        parts = _nullableInteger(j, 'parts'),
        createdAt = _text(j, 'createdAt'),
        dispatchedAt = _nullableText(j, 'dispatchedAt'),
        sentAt = _nullableText(j, 'sentAt'),
        deliveredAt = _nullableText(j, 'deliveredAt'),
        failedAt = _nullableText(j, 'failedAt'),
        super._(j);
}

class SimUsage {
  final int hour;
  final int day;
  final Map<String, Object?> rawJson;
  SimUsage.fromJson(Object? value) : this._(_object(value));
  SimUsage._(Map<String, Object?> j)
      : hour = _integer(j, 'hour'),
        day = _integer(j, 'day'),
        rawJson = Map.unmodifiable(j);
}

class Sim {
  final String id;
  final String? phoneNumber;
  final String? label;
  final String carrier;
  final String deviceId;
  final String deviceName;
  final bool online;
  final bool enabled;
  final bool available;
  final int hourlyLimit;
  final int dailyLimit;
  final SimUsage usage;
  final Map<String, Object?> rawJson;
  Sim.fromJson(Object? value) : this._(_object(value));
  Sim._(Map<String, Object?> j)
      : id = _text(j, 'id', nonempty: true),
        phoneNumber = _nullableText(j, 'phoneNumber'),
        label = _nullableText(j, 'label'),
        carrier = _text(j, 'carrier'),
        deviceId = _text(j, 'deviceId'),
        deviceName = _text(j, 'deviceName'),
        online = _boolean(j, 'online'),
        enabled = _boolean(j, 'enabled'),
        available = _boolean(j, 'available'),
        hourlyLimit = _integer(j, 'hourlyLimit'),
        dailyLimit = _integer(j, 'dailyLimit'),
        usage = SimUsage.fromJson(j['usage']),
        rawJson = Map.unmodifiable(j);
}

class Device {
  final String id;
  final String name;
  final String status;
  final int? battery;
  final List<Sim> sims;
  final Map<String, Object?> rawJson;
  Device.fromJson(Object? value) : this._(_object(value));
  Device._(Map<String, Object?> j)
      : id = _text(j, 'id', nonempty: true),
        name = _text(j, 'name'),
        status = _choice(j, 'status', ['online', 'offline']),
        battery = _nullableInteger(j, 'battery', max: 100),
        sims = _list(j['sims'], Sim.fromJson),
        rawJson = Map.unmodifiable(j);
}

class LocalizedText {
  final String uz;
  final String ru;
  final Map<String, Object?> rawJson;
  LocalizedText.fromJson(Object? value) : this._(_object(value));
  LocalizedText._(Map<String, Object?> j)
      : uz = _text(j, 'uz'),
        ru = _text(j, 'ru'),
        rawJson = Map.unmodifiable(j);
}

class Tariff {
  final String id;
  final String code;
  final LocalizedText name;
  final LocalizedText description;
  final int price;
  final int durationDays;
  final int includedSegments;
  final int overageRate;
  final int maxPhones;
  final int sortOrder;
  final bool isTrial;
  final bool isPayg;
  final Map<String, Object?> rawJson;
  Tariff.fromJson(Object? value) : this._(_object(value));
  Tariff._(Map<String, Object?> j)
      : id = _text(j, 'id', nonempty: true),
        code = _text(j, 'code'),
        name = LocalizedText.fromJson(j['name']),
        description = LocalizedText.fromJson(j['description']),
        price = _integer(j, 'price'),
        durationDays = _integer(j, 'durationDays'),
        includedSegments = _integer(j, 'includedSegments'),
        overageRate = _integer(j, 'overageRate'),
        maxPhones = _integer(j, 'maxPhones', min: 1),
        sortOrder = _integer(j, 'sortOrder', min: -_maxSafeInteger),
        isTrial = _boolean(j, 'isTrial'),
        isPayg = _boolean(j, 'isPayg'),
        rawJson = Map.unmodifiable(j);
}

class TariffListResponse {
  final List<Tariff> items;
  final Map<String, Object?> rawJson;
  TariffListResponse.fromJson(Object? value) : this._(_object(value));
  TariffListResponse._(Map<String, Object?> j)
      : items = _list(j['items'], Tariff.fromJson),
        rawJson = Map.unmodifiable(j);
}

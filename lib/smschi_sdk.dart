/// SMSchi public API for trusted Dart VM applications (not browser applications).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

part 'src/models.dart';
part 'src/transport.dart';

class SmschiError implements Exception {
  final String code;
  final String message;
  const SmschiError(this.code, this.message);
  @override
  String toString() => '$runtimeType: $message';
}

class SmschiNetworkError extends SmschiError {
  const SmschiNetworkError()
      : super('NETWORK_ERROR',
            'Network request failed; SMS submission outcome may be unknown');
}

class SmschiTimeoutError extends SmschiError {
  const SmschiTimeoutError()
      : super('TIMEOUT',
            'Operation timed out; this does not cancel queued server SMS');
}

class SmschiProtocolError extends SmschiError {
  const SmschiProtocolError()
      : super('INVALID_RESPONSE',
            'Invalid or unexpected SMSchi response; SMS submission outcome may be unknown');
}

class RateLimit {
  final int? limit, remaining;
  const RateLimit({this.limit, this.remaining});
}

class SmschiApiError extends SmschiError {
  final int status;

  /// May contain sensitive upstream data. Never log this field or whole responses.
  final Object? details;
  final Duration? retryAfter;
  final RateLimit rateLimit;
  SmschiApiError(
      {required this.status,
      required String code,
      this.details,
      this.retryAfter,
      this.rateLimit = const RateLimit()})
      : super(code, 'SMSchi API request failed (HTTP $status, $code)');
}

Never _argument() => throw ArgumentError('Invalid SMSchi input');
void _duration(Duration value, {bool zero = false, int max = 2147483647000}) {
  if (value.inMicroseconds < (zero ? 0 : 1) || value.inMicroseconds > max)
    _argument();
}

bool _phone(String value) {
  final normalized = value.replaceAll(RegExp(r'[\s\-().]'), '');
  return RegExp(r'^\+?[0-9]{7,15}$').hasMatch(normalized) &&
      !normalized.contains('\n');
}

String _identifier(String id) {
  if (id.isEmpty || id == '.' || id == '..') _argument();
  return Uri.encodeComponent(id);
}

String _base(String value) {
  try {
    return _baseChecked(value);
  } catch (_) {
    throw ArgumentError(
        'Invalid baseUrl. Use HTTPS or loopback HTTP without credentials, query or fragment.');
  }
}

String _baseChecked(String value) {
  if (value.split('://').last.split('/').first.contains('@') ||
      value.codeUnits.any((c) => c <= 32 || c == 127 || c == 92)) _argument();
  final Uri u;
  try {
    u = Uri.parse(value);
  } catch (_) {
    _argument();
  }
  if (!u.hasAuthority ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.authority.contains('@') ||
      u.port < 1 ||
      u.port > 65535 ||
      u.hasQuery ||
      u.hasFragment ||
      (u.scheme != 'https' &&
          !(u.scheme == 'http' &&
              ['localhost', '127.0.0.1', '::1'].contains(u.host)))) _argument();
  final path = u.path
      .replaceFirst(RegExp(r'/+$'), '')
      .replaceFirst(RegExp(r'/+api/v1$'), '');
  if (Uri.decodeComponent(path).endsWith('/api/v1')) _argument();
  return '${u.origin}$path';
}

class SmschiClient {
  final String _apiKey, _baseUrl;
  final Duration timeout, retryDelay;
  final int maxRetries;
  final SmschiTransport _transport;
  bool _closed = false;
  final Set<SmschiCancellation> _active = {};
  late final SmsResource sms = SmsResource._(this);
  late final SimsResource sims = SimsResource._(this);
  late final DevicesResource devices = DevicesResource._(this);
  late final TariffsResource tariffs = TariffsResource._(this);
  SmschiClient(
      {required String apiKey,
      String baseUrl = 'https://smschi.uz',
      this.timeout = const Duration(seconds: 15),
      this.maxRetries = 0,
      this.retryDelay = const Duration(milliseconds: 250),
      SmschiTransport? transport})
      : _apiKey = apiKey,
        _baseUrl = _base(baseUrl),
        _transport = transport ?? NativeSmschiTransport() {
    if (!apiKey.startsWith('smk_') ||
        apiKey.length <= 4 ||
        apiKey.codeUnits.any((c) => c < 33 || c > 126))
      throw ArgumentError('A valid smk_ API key is required');
    _duration(timeout);
    _duration(retryDelay, zero: true, max: 60000000);
    if (maxRetries < 0 || maxRetries > 3) _argument();
  }

  /// Checks the API key and connection, including accounts with no SIMs.
  Future<bool> healthCheck({Duration? timeout}) async {
    await sims.list(timeout: timeout);
    return true;
  }

  /// Releases local resources; never cancels SMS already queued on the server.
  void close() {
    if (_closed) return;
    _closed = true;
    for (final c in _active.toList()) {
      c._cancel();
    }
    try {
      _transport.close();
    } catch (_) {/* Cleanup must not leak diagnostics. */}
  }

  Future<T> _request<T>(String method, String path, T Function(Object?) decode,
      {Object? input, Duration? requestTimeout}) async {
    if (_closed) throw const SmschiNetworkError();
    final budget = requestTimeout ?? timeout;
    _duration(budget);
    final watch = Stopwatch()..start();
    final cancellation = SmschiCancellation._();
    _active.add(cancellation);
    final done = Completer<T>();
    final timer = Timer(budget, () {
      if (!done.isCompleted) done.completeError(const SmschiTimeoutError());
      cancellation._cancel();
    });
    final unregister = cancellation.onCancel(() {
      if (!done.isCompleted) done.completeError(const SmschiNetworkError());
    });
    Future<void> work() async {
      try {
        for (var attempt = 0;; attempt++) {
          if (watch.elapsed >= budget) throw const SmschiTimeoutError();
          if (cancellation.isCancelled) throw const SmschiNetworkError();
          try {
            SmschiResponse response;
            try {
              final request = SmschiRequest._(
                  method,
                  Uri.parse('$_baseUrl/api/v1$path'),
                  {
                    'Accept': 'application/json',
                    'User-Agent': 'SMSchi-Dart/0.1.1',
                    if (path != '/tariffs') 'X-API-Key': _apiKey,
                    if (input != null) 'Content-Type': 'application/json',
                  },
                  input == null ? null : utf8.encode(jsonEncode(input)),
                  cancellation);
              // Serialization may synchronously block the event loop.
              if (watch.elapsed >= budget) throw const SmschiTimeoutError();
              if (cancellation.isCancelled) throw const SmschiNetworkError();
              response = await _transport.send(request);
            } catch (e) {
              // A custom transport is also an upstream boundary: never trust
              // exception messages, including SDK-looking subclasses.
              if (e is SmschiProtocolError) throw const SmschiProtocolError();
              if (e is SmschiTimeoutError) throw const SmschiTimeoutError();
              throw const SmschiNetworkError();
            }
            final result = decode(_parse(response));
            if (watch.elapsed >= budget) throw const SmschiTimeoutError();
            if (!done.isCompleted) done.complete(result);
            break;
          } catch (e) {
            final transient = e is SmschiNetworkError ||
                e is SmschiApiError &&
                    [429, 500, 502, 503, 504].contains(e.status);
            if (method != 'GET' || !transient || attempt >= maxRetries) rethrow;
            final remaining = budget - watch.elapsed;
            if (remaining <= Duration.zero) throw const SmschiTimeoutError();
            var delay = retryDelay * (1 << attempt);
            if (e is SmschiApiError &&
                e.retryAfter != null &&
                e.retryAfter! > delay) delay = e.retryAfter!;
            if (delay > const Duration(seconds: 60) || delay >= remaining)
              rethrow;
            await _pause(delay, cancellation);
          }
        }
      } catch (e) {
        if (!done.isCompleted)
          done.completeError(watch.elapsed >= budget
              ? const SmschiTimeoutError()
              : (e is SmschiError ? e : const SmschiNetworkError()));
      }
    }

    unawaited(work());
    try {
      return await done.future;
    } finally {
      timer.cancel();
      unregister();
      cancellation._cancel();
      _active.remove(cancellation);
      watch.stop();
    }
  }

  Object? _parse(SmschiResponse response) {
    if (response.status < 100 ||
        response.status > 599 ||
        response.status >= 300 && response.status < 400 ||
        response.body.length > 1024 * 1024) throw const SmschiProtocolError();
    Object? data;
    try {
      data = jsonDecode(utf8.decode(response.body, allowMalformed: false));
    } catch (_) {
      if (response.status >= 200 && response.status < 300)
        throw const SmschiProtocolError();
    }
    if (response.status < 200 || response.status >= 300) {
      final error =
          data is Map && data['error'] is Map ? data['error'] as Map : const {};
      final rawCode = error['code'];
      final code = rawCode is String &&
              RegExp(r'^[A-Z][A-Z0-9_]{0,63}$').hasMatch(rawCode) &&
              !rawCode.contains('\n')
          ? rawCode
          : response.status == 403 &&
                  ascii.decode(response.body, allowInvalid: true).trim() ==
                      'error code: 1010'
              ? 'CLOUDFLARE_1010'
              : 'HTTP_${response.status}';
      throw SmschiApiError(
          status: response.status,
          code: code,
          details: error['details'],
          retryAfter: _retryAfter(response.headers['retry-after']),
          rateLimit: RateLimit(
              limit: _headerInteger(response.headers['x-ratelimit-limit']),
              remaining:
                  _headerInteger(response.headers['x-ratelimit-remaining'])));
    }
    return data;
  }
}

class SmsResource {
  final SmschiClient _client;
  SmsResource._(this._client);
  Future<SmsMessage> wait(String id,
      {String until = 'sent',
      Duration pollInterval = const Duration(seconds: 3),
      Duration timeout = const Duration(seconds: 60)}) async {
    _identifier(id);
    if (!['sent', 'delivered'].contains(until)) _argument();
    _duration(pollInterval);
    _duration(timeout);
    final watch = Stopwatch()..start();
    final cancellation = SmschiCancellation._();
    _client._active.add(cancellation);
    try {
      for (;;) {
        if (watch.elapsed >= timeout) throw const SmschiTimeoutError();
        if (_client._closed || cancellation.isCancelled)
          throw const SmschiNetworkError();
        final remaining = timeout - watch.elapsed;
        final message = await get(id,
            timeout: remaining < _client.timeout ? remaining : _client.timeout);
        if (watch.elapsed >= timeout) throw const SmschiTimeoutError();
        if (message.status == 'failed' ||
            message.status == 'delivered' ||
            until == 'sent' && message.status == 'sent') return message;
        final pauseBudget = timeout - watch.elapsed;
        if (pauseBudget <= Duration.zero) throw const SmschiTimeoutError();
        await _pause(pollInterval < pauseBudget ? pollInterval : pauseBudget,
            cancellation);
      }
    } finally {
      watch.stop();
      cancellation._cancel();
      _client._active.remove(cancellation);
    }
  }

  Future<SendSmsResponse> sendBatch(List<SendSmsInput> messages,
      {Duration? timeout}) async {
    if (messages.isEmpty || messages.length > 1000) _argument();
    final expectedCount = messages.length;
    final input = {'messages': messages.map((m) => m.toJson()).toList()};
    return _client._request('POST', '/sms',
        (data) => SendSmsResponse.fromJson(data, expectedCount: expectedCount),
        input: input, requestTimeout: timeout);
  }

  Future<SmsMessage> get(String id, {Duration? timeout}) async {
    final path = '/sms/${_identifier(id)}';
    return _client._request('GET', path, (data) {
      final message = SmsMessage.fromJson(data);
      if (message.id != id) throw const SmschiProtocolError();
      return message;
    }, requestTimeout: timeout);
  }

  Future<SendSmsResponse> send(
      {required String to,
      required String body,
      String? simId,
      String? deviceId,
      String? fromNumber,
      Duration? timeout}) async {
    final input = SendSmsInput(
        to: to,
        body: body,
        simId: simId,
        deviceId: deviceId,
        fromNumber: fromNumber);
    return _client._request('POST', '/sms',
        (data) => SendSmsResponse.fromJson(data, expectedCount: 1),
        input: input.toJson(), requestTimeout: timeout);
  }
}

class SimsResource {
  final SmschiClient _client;
  SimsResource._(this._client);
  Future<List<Sim>> list({Duration? timeout}) async {
    return _client._request('GET', '/sims', (data) => _list(data, Sim.fromJson),
        requestTimeout: timeout);
  }
}

class DevicesResource {
  final SmschiClient _client;
  DevicesResource._(this._client);
  Future<List<Device>> list({Duration? timeout}) async {
    return _client._request(
        'GET', '/devices', (data) => _list(data, Device.fromJson),
        requestTimeout: timeout);
  }
}

class TariffsResource {
  final SmschiClient _client;
  TariffsResource._(this._client);
  Future<TariffListResponse> list({Duration? timeout}) async {
    return _client._request('GET', '/tariffs', TariffListResponse.fromJson,
        requestTimeout: timeout);
  }
}

int? _headerInteger(String? value) {
  if (value == null ||
      value.contains('\n') ||
      !RegExp(r'^\d+$').hasMatch(value)) return null;
  final n = int.tryParse(value);
  return n != null && n <= _maxSafeInteger ? n : null;
}

Duration? _retryAfter(String? value) {
  if (value == null || value.isEmpty) return null;
  if (!value.contains('\n') && RegExp(r'^\d+(?:\.\d+)?$').hasMatch(value)) {
    final parts = value.split('.');
    final whole = parts.first.replaceFirst(RegExp(r'^0+'), '');
    if (whole.length > 10) return const Duration(microseconds: _maxSafeInteger);
    final seconds = whole.isEmpty ? 0 : int.parse(whole);
    final fraction = parts.length == 2 ? parts.last : '';
    final firstSix = fraction.padRight(6, '0').substring(0, 6);
    var micros = seconds * 1000000 + int.parse(firstSix);
    if (fraction.length > 6 &&
        fraction.substring(6).codeUnits.any((c) => c != 48)) micros++;
    return Duration(
        microseconds: micros > _maxSafeInteger ? _maxSafeInteger : micros);
  }
  try {
    final delta = HttpDate.parse(value).difference(DateTime.now());
    return delta.isNegative ? Duration.zero : delta;
  } catch (_) {
    return null;
  }
}

Future<void> _pause(Duration delay, SmschiCancellation cancellation) async {
  final done = Completer<void>();
  final watch = Stopwatch()..start();
  Timer? timer;
  void wake() {
    if (done.isCompleted) return;
    final remaining = delay.inMicroseconds - watch.elapsedMicroseconds;
    if (remaining <= 0) {
      done.complete();
    } else {
      // Timer truncates to milliseconds. Round up and recheck a monotonic
      // target: even an early wake must not shorten the server's minimum wait.
      timer = Timer(Duration(milliseconds: (remaining + 999) ~/ 1000), wake);
    }
  }

  wake();
  final unregister = cancellation.onCancel(() {
    timer?.cancel();
    if (!done.isCompleted) done.completeError(const SmschiNetworkError());
  });
  try {
    await done.future;
  } finally {
    timer?.cancel();
    watch.stop();
    unregister();
  }
}

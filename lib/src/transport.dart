part of '../smschi_sdk.dart';

/// A custom transport must not log headers, bodies or upstream exceptions.
/// It must observe cancellation before performing any deferred write.
abstract class SmschiTransport {
  Future<SmschiResponse> send(SmschiRequest request);
  void close();
}

class SmschiCancellation {
  bool _cancelled = false;
  final Set<void Function()> _callbacks = {};
  SmschiCancellation._();
  bool get isCancelled => _cancelled;

  /// Registers an abort callback. Returns a function that removes it.
  void Function() onCancel(void Function() callback) {
    if (_cancelled) {
      try {
        callback();
      } catch (_) {}
    } else {
      _callbacks.add(callback);
    }
    return () => _callbacks.remove(callback);
  }

  void _cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final callback in _callbacks.toList()) {
      try {
        callback();
      } catch (_) {}
    }
    _callbacks.clear();
  }
}

class SmschiRequest {
  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final List<int>? body;
  final SmschiCancellation cancellation;
  SmschiRequest._(this.method, this.uri, Map<String, String> headers,
      List<int>? body, this.cancellation)
      : headers = Map.unmodifiable(headers),
        body = body == null ? null : List.unmodifiable(body);
}

class SmschiResponse {
  final int status;
  final Map<String, String> headers;
  final List<int> body;
  SmschiResponse(
      {required this.status,
      Map<String, String> headers = const {},
      required List<int> body})
      : headers = Map.unmodifiable(
            {for (final e in headers.entries) e.key.toLowerCase(): e.value}),
        body = List.unmodifiable(body);
}

/// Native Dart VM transport. Never follows redirects. Aborts connections,
/// including pending TLS handshakes, and body streams on deadline or close.
class NativeSmschiTransport implements SmschiTransport {
  bool _closed = false;
  final Set<void Function()> _active = {};
  @override
  void close() {
    if (_closed) return;
    _closed = true;
    for (final cancel in _active.toList()) {
      cancel();
    }
  }

  @override
  Future<SmschiResponse> send(SmschiRequest request) async {
    if (_closed) throw const SmschiNetworkError();
    // A request owns its client and raw connection. Sharing a connecting
    // HttpClient would make one request's cancellation affect other callers.
    final http = HttpClient();
    ConnectionTask<RawSocket>? connecting;
    RawSocket? tcp;
    _NativeSocket? socket;
    var cancelled = false;
    HttpClientRequest? outgoing;
    StreamSubscription<List<int>>? subscription;
    final completed = Completer<SmschiResponse>();
    void safeCancel() {
      if (cancelled) return;
      cancelled = true;
      try {
        connecting?.cancel();
        // SecureSocket.startConnect only cancels TCP *establishment* in the
        // SDK. Retain raw TCP ownership across the TLS handshake as well.
        final closing = tcp?.close();
        if (closing != null) unawaited(closing.catchError((Object _) => tcp!));
        socket?.destroy();
        http.close(force: true);
      } catch (_) {}
      try {
        outgoing?.abort();
      } catch (_) {}
      try {
        final future = subscription?.cancel();
        if (future != null) unawaited(future.catchError((Object _) {}));
      } catch (_) {}
      if (!completed.isCompleted)
        completed.completeError(const SmschiNetworkError());
    }

    Future<Socket> connect(Uri uri) async {
      connecting = await RawSocket.startConnect(uri.host, uri.port);
      if (cancelled) connecting!.cancel();
      final raw = tcp = await connecting!.socket;
      if (cancelled) {
        await raw.close();
        throw const SmschiNetworkError();
      }
      final stream = uri.scheme == 'https'
          ? await RawSecureSocket.secure(raw, host: uri.host)
          : raw;
      if (cancelled) {
        await stream.close();
        throw const SmschiNetworkError();
      }
      return socket = _NativeSocket(stream);
    }

    http.connectionFactory = (uri, proxyHost, proxyPort) async {
      // HttpClient's default is direct. Do not silently add proxy semantics.
      if (proxyHost != null || proxyPort != null)
        throw const SmschiNetworkError();
      return ConnectionTask.fromSocket(connect(uri), safeCancel);
    };
    _active.add(safeCancel);
    final unregister = request.cancellation.onCancel(safeCancel);
    Future<void> run() async {
      try {
        if (cancelled || request.cancellation.isCancelled)
          throw const SmschiNetworkError();
        outgoing = await http.openUrl(request.method, request.uri);
        if (cancelled || request.cancellation.isCancelled) {
          outgoing!.abort();
          throw const SmschiNetworkError();
        }
        outgoing!.followRedirects = false;
        request.headers
            .forEach((key, value) => outgoing!.headers.set(key, value));
        if (request.body != null) outgoing!.add(request.body!);
        final response = await outgoing!.close();
        if (request.cancellation.isCancelled) {
          safeCancel();
          return;
        }
        final bytes = BytesBuilder(copy: false);
        subscription = response.listen((chunk) {
          if (completed.isCompleted) return;
          if (bytes.length + chunk.length > 1024 * 1024) {
            completed.completeError(const SmschiProtocolError());
            safeCancel();
            return;
          }
          bytes.add(chunk);
        }, onError: (Object _) {
          if (!completed.isCompleted)
            completed.completeError(const SmschiNetworkError());
        }, onDone: () {
          final headers = <String, String>{};
          response.headers
              .forEach((name, values) => headers[name] = values.join(','));
          if (!completed.isCompleted)
            completed.complete(SmschiResponse(
                status: response.statusCode,
                headers: headers,
                body: bytes.takeBytes()));
        }, cancelOnError: true);
      } catch (_) {
        if (!completed.isCompleted)
          completed.completeError(const SmschiNetworkError());
      }
    }

    unawaited(run());
    try {
      return await completed.future;
    } finally {
      unregister();
      _active.remove(safeCancel);
      safeCancel();
      try {
        await subscription?.cancel();
      } catch (_) {}
    }
  }
}

// HttpClient.connectionFactory accepts Socket, not RawSocket. This private
// adapter keeps the cancellable raw TCP handle available while TLS is pending;
// HttpClient still owns HTTP framing, headers and response parsing. Both clear
// loopback HTTP and validated TLS use the same stream/backpressure path.
class _NativeSocket extends Stream<Uint8List> implements Socket {
  final RawSocket _raw;
  late final StreamController<Uint8List> _input;
  late final IOSink _output;
  late final StreamSubscription<RawSocketEvent> _events;
  Completer<void>? _writable;
  bool _destroyed = false;

  _NativeSocket(this._raw) {
    _input = StreamController<Uint8List>(
        onPause: () => _raw.readEventsEnabled = false,
        onResume: () => _raw.readEventsEnabled = true,
        onCancel: destroy);
    _output = IOSink(_NativeSocketConsumer(this));
    // An abort can fail a pending write even if HTTP has not awaited it yet.
    unawaited(_output.done.catchError((Object _) {}));
    _events = _raw.listen((event) {
      if (event == RawSocketEvent.read) {
        final bytes = _raw.read();
        if (bytes != null && !_input.isClosed) _input.add(bytes);
      } else if (event == RawSocketEvent.write) {
        final writable = _writable;
        _writable = null;
        if (writable != null && !writable.isCompleted) writable.complete();
      } else if (event == RawSocketEvent.readClosed) {
        if (!_input.isClosed) unawaited(_input.close());
      }
    }, onError: (Object error, StackTrace stack) {
      if (!_input.isClosed) _input.addError(error, stack);
      destroy();
    }, onDone: destroy);
  }

  Future<void> _write(List<int> bytes) async {
    var offset = 0;
    while (offset < bytes.length) {
      if (_destroyed) throw const SmschiNetworkError();
      offset += _raw.write(bytes, offset, bytes.length - offset);
      if (offset < bytes.length) {
        final writable = _writable = Completer<void>();
        _raw.writeEventsEnabled = true;
        await writable.future;
      }
    }
  }

  @override
  void destroy() {
    if (_destroyed) return;
    _destroyed = true;
    final writable = _writable;
    _writable = null;
    if (writable != null && !writable.isCompleted)
      writable.completeError(const SmschiNetworkError());
    unawaited(_events.cancel());
    unawaited(_raw.close());
    // Close the sink controller too; abort may already have failed its stream.
    try {
      unawaited(_output.close().catchError((Object _) {}));
    } catch (_) {}
    if (!_input.isClosed) unawaited(_input.close());
  }

  @override
  StreamSubscription<Uint8List> listen(void Function(Uint8List)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _input.stream.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  Encoding get encoding => _output.encoding;
  @override
  set encoding(Encoding value) => _output.encoding = value;
  @override
  void add(List<int> data) => _output.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _output.addError(error, stackTrace);
  @override
  Future<void> addStream(Stream<List<int>> stream) => _output.addStream(stream);
  @override
  void write(Object? object) => _output.write(object);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _output.writeAll(objects, separator);
  @override
  void writeln([Object? object = '']) => _output.writeln(object);
  @override
  void writeCharCode(int charCode) => _output.writeCharCode(charCode);
  @override
  Future<void> flush() => _output.flush();
  @override
  Future<void> close() => _output.close();
  @override
  Future<void> get done => _output.done;
  @override
  InternetAddress get address => _raw.address;
  @override
  InternetAddress get remoteAddress => _raw.remoteAddress;
  @override
  int get port => _raw.port;
  @override
  int get remotePort => _raw.remotePort;
  @override
  bool setOption(SocketOption option, bool enabled) =>
      _raw.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) => _raw.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _raw.setRawOption(option);

  // Socket's library-private detach hook is deliberately unsupported: this
  // adapter is supplied only after TLS (if any), never upgraded or proxied.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NativeSocketConsumer implements StreamConsumer<List<int>> {
  final _NativeSocket socket;
  _NativeSocketConsumer(this.socket);
  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final bytes in stream) {
      await socket._write(bytes);
    }
  }

  @override
  Future<void> close() async {
    if (!socket._destroyed) socket._raw.shutdown(SocketDirection.send);
  }
}

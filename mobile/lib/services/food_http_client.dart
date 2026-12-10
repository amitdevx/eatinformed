import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

/// Token that aborts an in-flight [FoodHttpClient.requestJson] HTTP request cleanly.
class HttpRequestCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void whenCancelled(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) => _listeners.remove(listener);

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final copy = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final fn in copy) {
      try {
        fn();
      } catch (_) {}
    }
  }
}

/// Shared HTTP JSON transport reusing connections and bounding response size (EI-044, EI-045).
class FoodHttpClient {
  FoodHttpClient._();

  static const int defaultMaxResponseBytes = 512 * 1024;
  static HttpClient? _sharedClient;
  static HttpOverrides? _clientOverrides;

  static HttpClient _acquireClient(Duration connectionTimeout) {
    final currentOverrides = HttpOverrides.current;
    if (_sharedClient == null || !identical(_clientOverrides, currentOverrides)) {
      _sharedClient?.close(force: false);
      _clientOverrides = currentOverrides;
      _sharedClient = HttpClient()
        ..connectionTimeout = connectionTimeout
        ..idleTimeout = const Duration(seconds: 15);
    } else {
      _sharedClient!.connectionTimeout = connectionTimeout;
    }
    return _sharedClient!;
  }

  @visibleForTesting
  static void reset() {
    _sharedClient?.close(force: true);
    _sharedClient = null;
    _clientOverrides = null;
  }

  /// Sends an HTTP request and parses a size-bounded JSON object response.
  static Future<({int statusCode, Map<String, dynamic> body})> requestJson(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? jsonBody,
    Duration connectionTimeout = const Duration(seconds: 10),
    Duration requestTimeout = const Duration(seconds: 15),
    int maxResponseBytes = defaultMaxResponseBytes,
    HttpRequestCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw TimeoutException('Request cancelled before start');
    }
    final elapsed = Stopwatch()..start();
    final interrupted = Completer<Never>();
    HttpClientRequest? request;
    StreamIterator<List<int>>? stream;
    var stopped = false;
    late final Timer timer;

    void stop(String reason) {
      if (stopped) return;
      stopped = true;
      timer.cancel();
      interrupted.completeError(TimeoutException(reason));
      request?.abort();
      if (stream case final body?) unawaited(body.cancel());
    }

    void cancel() => stop('Request cancelled');
    timer = Timer(requestTimeout, () => stop('Request deadline exceeded'));
    final operation = () async {
      final opened = await _acquireClient(connectionTimeout).openUrl(method, uri);
      if (stopped) {
        opened.abort();
        throw TimeoutException('Request ended before connection opened');
      }
      request = opened;
      opened.headers.set('Accept', 'application/json');
      headers?.forEach((key, value) => opened.headers.set(key, value));
      if (jsonBody != null) {
        opened.headers.set('Content-Type', 'application/json');
        opened.add(utf8.encode(jsonEncode(jsonBody)));
      }
      final response = await opened.close();
      if (stopped) {
        await response.listen(null).cancel();
        throw TimeoutException('Request ended before response arrived');
      }
      final body = StreamIterator<List<int>>(response);
      stream = body;
      final builder = BytesBuilder(copy: false);
      try {
        while (await body.moveNext()) {
          final chunk = body.current;
          if (builder.length + chunk.length > maxResponseBytes) {
            throw const FormatException('Server response exceeded maximum allowed size.');
          }
          builder.add(chunk);
        }
      } finally {
        await body.cancel();
        stream = null;
      }
      final dynamic decoded;
      try {
        decoded = jsonDecode(utf8.decode(builder.takeBytes()));
      } on FormatException {
        throw FormatException('Invalid JSON response (${response.statusCode}).');
      }
      if (elapsed.elapsed >= requestTimeout) throw TimeoutException('Request deadline exceeded');
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid server response format');
      }
      return (statusCode: response.statusCode, body: decoded);
    }();
    final result = Future.any([operation, interrupted.future]);
    cancelToken?.whenCancelled(cancel);
    try {
      return await result;
    } finally {
      timer.cancel();
      cancelToken?.removeListener(cancel);
    }
  }
}

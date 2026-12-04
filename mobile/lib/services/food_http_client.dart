import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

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
  }) async {
    final client = _acquireClient(connectionTimeout);
    final request = await client.openUrl(method, uri).timeout(requestTimeout);
    request.headers.set('Accept', 'application/json');
    headers?.forEach((key, value) => request.headers.set(key, value));
    if (jsonBody != null) {
      request.headers.set('Content-Type', 'application/json');
      request.add(utf8.encode(jsonEncode(jsonBody)));
    }
    final response = await request.close().timeout(requestTimeout);
    final builder = BytesBuilder(copy: false);
    var totalBytes = 0;
    await for (final chunk in response.timeout(requestTimeout)) {
      totalBytes += chunk.length;
      if (totalBytes > maxResponseBytes) {
        request.abort();
        throw const FormatException('Server response exceeded maximum allowed size.');
      }
      builder.add(chunk);
    }
    final raw = utf8.decode(builder.takeBytes());
    final dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw FormatException('Invalid JSON response (${response.statusCode}).');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid server response format');
    }
    return (statusCode: response.statusCode, body: decoded);
  }
}

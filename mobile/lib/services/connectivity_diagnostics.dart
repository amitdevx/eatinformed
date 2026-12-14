import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'catalog_sync_schedule.dart';
import 'food_auth_service.dart';

/// On-demand, sanitized probes. No token, response body, address or certificate is retained.
class ConnectivityDiagnostics {
  static const _device = MethodChannel('eatinformed/device');

  static Future<Map<String, Object?>> packageInfo() async {
    try {
      final raw = await _device.invokeMapMethod<String, Object?>('packageDiagnostics');
      return raw ?? const {};
    } catch (_) {
      return const {'status': 'Package details unavailable'};
    }
  }

  static Future<List<({String label, String host, String result})>> probe() async {
    Uri? catalog;
    try {
      catalog = await CatalogSyncSchedule.instance.manifestUrl;
    } catch (_) {
      // The configuration row below reports the missing source without a request.
    }
    final targets = <(String, Uri)>[
      ('Control', Uri.https('example.com', '/')),
      ('EatInformed API', Uri.parse(FoodAuthService.defaultApiOrigin)),
      if (catalog != null) ('Catalog manifest', catalog),
    ];
    final reports = <({String label, String host, String result})>[];
    for (final (label, uri) in targets) {
      reports.add((label: label, host: uri.host, result: await _probeOne(uri)));
    }
    if (catalog == null) {
      reports.add((label: 'Catalog manifest', host: 'unavailable', result: 'Source configuration unavailable'));
    }
    return reports;
  }

  static Future<String> _probeOne(Uri uri) async {
    try {
      final addresses = await InternetAddress.lookup(uri.host)
          .timeout(const Duration(seconds: 7));
      if (addresses.isEmpty) return 'DNS: no address';
    } on SocketException {
      return 'DNS: failed';
    } on TimeoutException {
      return 'DNS: timed out';
    } catch (_) {
      return 'DNS: unavailable';
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.followRedirects = false;
      final response = await request.close().timeout(const Duration(seconds: 12));
      final code = response.statusCode;
      await response.listen(null).cancel();
      return 'DNS: OK · TLS: OK · HTTP: $code';
    } on HandshakeException {
      return 'DNS: OK · TLS: failed';
    } on SocketException {
      return 'DNS: OK · connection: failed';
    } on TimeoutException {
      return 'DNS: OK · connection: timed out';
    } catch (_) {
      return 'DNS: OK · request: failed';
    } finally {
      client.close(force: true);
    }
  }
}

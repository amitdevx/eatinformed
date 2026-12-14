import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'catalog_lookup.dart';
import 'catalog_manifest.dart';

/// A public reference-data endpoint. No Supabase credential is used by the app.
const catalogManifestUrl = String.fromEnvironment(
  'EATINFORMED_CATALOG_MANIFEST_URL',
  defaultValue: 'https://rrisxbvdljrvnhvlbcgu.supabase.co/storage/v1/object/public/eatinformed-catalog/latest.json',
);

class CatalogProgress {
  const CatalogProgress(this.stage, this.current, this.total, {this.message});
  final String stage;
  final int current;
  final int total;
  final String? message;
}

enum CatalogCheckOutcome { unchanged, updated }

/// Manifest checks are explicit; callers schedule them outside startup readiness.
class CatalogUpdater {
  CatalogUpdater._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'progress' || call.arguments is! Map) return;
      final data = call.arguments as Map;
      progress.value = CatalogProgress(
        data['stage']?.toString() ?? 'verify',
        (data['current'] as num?)?.toInt() ?? 0,
        (data['total'] as num?)?.toInt() ?? 0,
      );
    });
  }
  static final instance = CatalogUpdater._();
  static const _channel = MethodChannel('eatinformed/catalog');
  static const _marginBytes = 64 * 1024 * 1024;
  final progress = ValueNotifier<CatalogProgress>(const CatalogProgress('idle', 0, 0));
  Future<CatalogCheckOutcome>? _inFlight;
  HttpClientRequest? _request;
  HttpClient? _client;
  bool _cancelled = false;

  Future<CatalogCheckOutcome> checkAndUpdate() => _inFlight ??= _run().whenComplete(() => _inFlight = null);

  Future<void> cancel() async {
    _cancelled = true;
    _request?.abort();
    _client?.close(force: true);
    await _channel.invokeMethod<void>('cancelInstall');
  }

  void _checkCancelled() {
    if (_cancelled) throw const CatalogUpdateException('Catalog update cancelled.');
  }

  Future<CatalogCheckOutcome> _run() async {
    _cancelled = false;
    File? archive;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    _client = client;
    try {
      await _channel.invokeMethod<void>('beginInstall');
      _checkCancelled();
      final manifestUrl = Uri.parse(catalogManifestUrl);
      if (manifestUrl.scheme != 'https') throw const CatalogUpdateException('Catalog source is not trusted.');
      progress.value = const CatalogProgress('check', 0, 0);
      final manifestBytes = await _getBounded(client, manifestUrl, 16384);
      _checkCancelled();
      final manifest = CatalogManifest.parse(manifestBytes, manifestUrl: manifestUrl,
          appVersion: await CatalogLookup.instance.appVersion);
      final installed = await CatalogLookup.instance.installedRelease;
      if (installed?.version == manifest.version) {
        progress.value = const CatalogProgress('unchanged', 0, 0);
        return CatalogCheckOutcome.unchanged;
      }
      if (installed != null && !manifest.publishedAt.isAfter(installed.publishedAt)) {
        throw const CatalogUpdateException('The available catalog is older than the installed catalog.');
      }
      final space = await CatalogLookup.instance.space();
      // Available bytes already exclude the currently installed DB; its size is retained during update.
      final requiredFree = manifest.archiveBytes + manifest.databaseBytes + _marginBytes;
      if (space.availableBytes < requiredFree) {
        throw CatalogUpdateException('Free ${_formatBytes(requiredFree)} before downloading this catalog.');
      }
      final dir = await getTemporaryDirectory();
      final random = Random.secure();
      final token = List.generate(12, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      archive = File('${dir.path}/catalog_$token.zip');
      await _download(client, manifest.archiveUrl, archive, manifest.archiveBytes);
      _checkCancelled();
      progress.value = CatalogProgress('verify', 0, manifest.archiveBytes);
      final install = await _channel.invokeMethod<Map<Object?, Object?>>('install', {
        'path': archive.path,
        'version': manifest.version,
        'sha256': manifest.sha256,
        'archiveBytes': manifest.archiveBytes,
        'databaseBytes': manifest.databaseBytes,
        'productCount': manifest.productCount,
        'aliasCount': manifest.aliasCount,
        'schemaVersion': manifest.schemaVersion,
        'publishedAtMillis': manifest.publishedAt.millisecondsSinceEpoch,
      });
      // Native activation has completed; a late Cancel tap cannot undo the new version.
      if (install?['unchanged'] == true) {
        CatalogLookup.instance.installed.value = true;
        progress.value = const CatalogProgress('unchanged', 0, 0);
        return CatalogCheckOutcome.unchanged;
      }
      CatalogLookup.instance.installed.value = true;
      progress.value = const CatalogProgress('done', 0, 0);
      return CatalogCheckOutcome.updated;
    } catch (error) {
      progress.value = CatalogProgress(_cancelled ? 'cancelled' : 'failed', 0, 0,
          message: _cancelled ? 'Catalog update cancelled.' : error.toString());
      rethrow;
    } finally {
      client.close(force: true);
      if (archive != null && await archive.exists()) await archive.delete();
      _request = null;
      _client = null;
    }
  }

  Future<List<int>> _getBounded(HttpClient client, Uri url, int limit) async {
    final request = await client.getUrl(url);
    _request = request;
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != HttpStatus.ok || response.contentLength > limit) {
      throw CatalogUpdateException('Catalog manifest is unavailable (HTTP ${response.statusCode}).');
    }
    final bytes = <int>[];
    final elapsed = Stopwatch()..start();
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      _checkCancelled();
      if (elapsed.elapsed > const Duration(seconds: 30)) {
        throw const CatalogUpdateException('Catalog manifest check timed out.');
      }
      bytes.addAll(chunk);
      if (bytes.length > limit) throw const CatalogUpdateException('Catalog manifest is too large.');
    }
    _request = null;
    return bytes;
  }

  Future<void> _download(HttpClient client, Uri url, File destination, int declaredBytes) async {
    final request = await client.getUrl(url);
    _request = request;
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok ||
        (response.contentLength >= 0 && response.contentLength != declaredBytes)) {
      throw CatalogUpdateException('Catalog download is unavailable (HTTP ${response.statusCode}).');
    }
    var received = 0;
    final elapsed = Stopwatch()..start();
    final output = destination.openWrite();
    try {
      await for (final chunk in response.timeout(const Duration(minutes: 3))) {
        _checkCancelled();
        if (elapsed.elapsed > const Duration(minutes: 5)) {
          throw const CatalogUpdateException('Catalog download timed out. Retry later.');
        }
        received += chunk.length;
        if (received > declaredBytes) throw const CatalogUpdateException('Catalog download exceeded its declared size.');
        output.add(chunk);
        progress.value = CatalogProgress('download', received, declaredBytes);
      }
      await output.flush();
      if (received != declaredBytes) throw const CatalogUpdateException('Catalog download was incomplete.');
    } finally {
      await output.close();
      _request = null;
    }
  }

  static String _formatBytes(int bytes) => '${(bytes / (1024 * 1024)).ceil()} MB';
}

class CatalogUpdateException implements Exception {
  const CatalogUpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

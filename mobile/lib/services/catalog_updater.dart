import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'catalog_lookup.dart';
import 'catalog_manifest.dart';
import 'catalog_sync_schedule.dart';

class CatalogProgress {
  const CatalogProgress(this.stage, this.current, this.total, {this.message});
  final String stage;
  final int current;
  final int total;
  final String? message;
  bool get isActive => const {'check', 'download', 'verify', 'extract', 'activate'}.contains(stage);
}

enum CatalogCheckOutcome { unchanged, updated }

/// Manifest checks are explicit; callers schedule them outside startup readiness.
class CatalogUpdater {
  CatalogUpdater._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'progress' || call.arguments is! Map) return;
      final data = call.arguments as Map;
      _emit(CatalogProgress(
        data['stage']?.toString() ?? 'verify',
        (data['current'] as num?)?.toInt() ?? 0,
        (data['total'] as num?)?.toInt() ?? 0,
      ));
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
  DateTime? _lastReportedAt;
  String? _lastReportedStage;
  Future<void> _pendingReport = Future<void>.value();

  void _emit(CatalogProgress next) {
    progress.value = next;
    if (kIsWeb || !Platform.isAndroid) return;
    final now = DateTime.now();
    if (next.stage == _lastReportedStage && next.isActive &&
        _lastReportedAt != null && now.difference(_lastReportedAt!) < const Duration(milliseconds: 700)) {
      return;
    }
    _lastReportedAt = now;
    _lastReportedStage = next.stage;
    _pendingReport = _pendingReport.then((_) => CatalogSyncSchedule.instance
        .reportManualProgress(next.stage, next.current, next.total)).catchError((Object _) {});
  }

  Future<CatalogCheckOutcome> checkAndUpdate() => _inFlight ??= _run().whenComplete(() => _inFlight = null);

  Future<void> cancel() async {
    if (_inFlight == null) return;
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
    var acquired = false;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    _client = client;
    try {
      await _channel.invokeMethod<void>('beginInstall');
      acquired = true;
      _checkCancelled();
      final manifestUrl = await CatalogSyncSchedule.instance.manifestUrl;
      _emit(const CatalogProgress('check', 0, 0));
      final manifestBytes = await _getBounded(client, manifestUrl, 16384);
      _checkCancelled();
      final manifest = CatalogManifest.parse(manifestBytes, manifestUrl: manifestUrl,
          appVersion: await CatalogLookup.instance.appVersion);
      final installed = await CatalogLookup.instance.installedRelease;
      final space = await CatalogLookup.instance.space();
      if (installed?.version == manifest.version &&
          space.installedBytes == manifest.databaseBytes &&
          await CatalogLookup.instance.ready) {
        _emit(const CatalogProgress('unchanged', 0, 0));
        return CatalogCheckOutcome.unchanged;
      }
      if (installed != null && installed.version != manifest.version &&
          !manifest.publishedAt.isAfter(installed.publishedAt)) {
        throw const CatalogUpdateException('The available catalog is older than the installed catalog.');
      }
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
      _emit(CatalogProgress('verify', 0, manifest.archiveBytes));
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
      // Do not advertise a catalog as ready until the actual SQLite reader opens it.
      if (!await CatalogLookup.instance.ready) {
        throw const CatalogUpdateException('The catalog could not be opened. Retry catalog download.');
      }
      // Native activation has completed; a late Cancel tap cannot undo the new version.
      if (install?['unchanged'] == true) {
        _emit(const CatalogProgress('unchanged', 0, 0));
        return CatalogCheckOutcome.unchanged;
      }
      _emit(const CatalogProgress('done', 0, 0));
      return CatalogCheckOutcome.updated;
    } catch (error) {
      _emit(CatalogProgress(_cancelled ? 'cancelled' : 'failed', 0, 0,
          message: _cancelled ? 'Catalog update cancelled.' : catalogErrorMessage(error)));
      rethrow;
    } finally {
      client.close(force: true);
      try {
        if (archive != null && await archive.exists()) await archive.delete();
      } on FileSystemException {
        // An inaccessible cache file must not strand the shared operation gate.
      }
      _request = null;
      _client = null;
      await _pendingReport.timeout(const Duration(seconds: 2), onTimeout: () {});
      try {
        if (acquired) await _channel.invokeMethod<void>('endInstall');
      } catch (_) {
        // The Android process may already be closing; its in-memory gate then resets.
      }
    }
  }

  Future<List<int>> _getBounded(HttpClient client, Uri url, int limit) async {
    final request = await client.getUrl(url);
    _request = request;
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode == HttpStatus.badRequest || response.statusCode == HttpStatus.notFound) {
      throw const CatalogUpdateException('The catalog release is not published yet. Try again later.');
    }
    if (response.statusCode != HttpStatus.ok || response.contentLength > limit) {
      throw const CatalogUpdateException('Catalog check is unavailable. Try again later.');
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
        _emit(CatalogProgress('download', received, declaredBytes));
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

String catalogErrorMessage(Object error) {
  if (error is PlatformException && error.code == 'catalog_busy') {
    return 'A catalog update is already running. Check its progress in Settings.';
  }
  if (error is SocketException) return 'Cannot reach the catalog. Check your connection and try again.';
  if (error is HandshakeException) return 'The secure catalog connection failed. Try again later.';
  if (error is FormatException) return 'This catalog release is not compatible with this app.';
  if (error is CatalogUpdateException) return error.message;
  return 'Catalog update failed. Try again.';
}

class CatalogUpdateException implements Exception {
  const CatalogUpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

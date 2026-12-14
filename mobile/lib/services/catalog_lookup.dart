import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Queries the installed reference catalog; no auth, network, or full-table load.
class CatalogLookup {
  CatalogLookup._();
  static final instance = CatalogLookup._();
  static const _channel = MethodChannel('eatinformed/catalog');
  final ValueNotifier<bool?> installed = ValueNotifier<bool?>(null);

  Future<bool> get ready async {
    final value = await _channel.invokeMethod<bool>('ready') ?? false;
    installed.value = value;
    return value;
  }

  Future<String> get appVersion async => await _channel.invokeMethod<String>('appVersion') ?? '0.0.0';

  Future<String?> get attribution => _channel.invokeMethod<String>('attribution');

  Future<void> removeDownloadedCatalog() async {
    await _channel.invokeMethod<void>('remove');
    installed.value = false;
  }

  Future<({String version, DateTime publishedAt})?> get installedRelease async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('installedRelease');
    if (raw == null || raw['version'] is! String) return null;
    return (
      version: raw['version'] as String,
      publishedAt: DateTime.fromMillisecondsSinceEpoch((raw['publishedAtMillis'] as num?)?.toInt() ?? 0, isUtc: true),
    );
  }

  Future<({int availableBytes, int installedBytes})> space() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('space') ?? const {};
    return (
      availableBytes: (raw['availableBytes'] as num?)?.toInt() ?? 0,
      installedBytes: (raw['installedBytes'] as num?)?.toInt() ?? 0,
    );
  }

  Future<Map<String, dynamic>?> barcode(String value) async {
    if (!RegExp(r'^[0-9]{8,14}$').hasMatch(value)) return null;
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('barcode', {'value': value});
    return raw == null ? null : Map<String, dynamic>.from(raw);
  }

  Future<List<Map<String, dynamic>>> alias(String value) => _list('alias', value);

  Future<List<Map<String, dynamic>>> search(String value) => _list('search', value);

  Future<List<Map<String, dynamic>>> _list(String method, String value) async {
    final query = value.trim();
    final raw = await _channel.invokeMethod<List<Object?>>(
      method,
      {'value': query.length > 80 ? query.substring(0, 80) : query},
    );
    return [
      for (final item in raw ?? const [])
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }
}

import 'package:flutter/services.dart';

class CatalogSyncSchedule {
  CatalogSyncSchedule._();
  static final instance = CatalogSyncSchedule._();
  static const _channel = MethodChannel('eatinformed/catalog_sync');
  static const intervals = [1, 3, 7, 14, 30];

  Future<({bool enabled, int days, bool wifiOnly, String lastStatus, DateTime? lastCheckedAt})> read() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('status') ?? const {};
    final at = (raw['lastCheckedAt'] as num?)?.toInt() ?? 0;
    return (
      enabled: raw['enabled'] != false,
      days: (raw['days'] as num?)?.toInt() ?? 7,
      wifiOnly: raw['wifiOnly'] != false,
      lastStatus: raw['lastStatus']?.toString() ?? 'never',
      lastCheckedAt: at > 0 ? DateTime.fromMillisecondsSinceEpoch(at) : null,
    );
  }

  Future<void> set({required bool enabled, required int days, required bool wifiOnly}) async {
    if (!intervals.contains(days)) throw ArgumentError.value(days, 'days');
    await _channel.invokeMethod<Map<Object?, Object?>>('schedule', {
      'enabled': enabled,
      'days': days,
      'wifiOnly': wifiOnly,
    });
  }
}

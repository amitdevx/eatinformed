import 'package:flutter/services.dart';

class CatalogSyncSchedule {
  CatalogSyncSchedule._();
  static final instance = CatalogSyncSchedule._();
  static const _channel = MethodChannel('eatinformed/catalog_sync');
  static const intervals = [1, 3, 7, 14, 30];
  Future<void> _modeWrites = Future<void>.value();

  Future<Uri> get manifestUrl async {
    final raw = await _channel.invokeMethod<String>('manifestUrl');
    final uri = raw == null ? null : Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        !uri.path.endsWith('/latest.json') || uri.userInfo.isNotEmpty ||
        uri.hasQuery || uri.hasFragment) {
      throw const FormatException('Invalid catalog source.');
    }
    return uri;
  }

  Future<({bool enabled, bool scheduled, bool notifications, String activeMode, String operation, int days, bool wifiOnly,
      String lastStatus, DateTime? lastCheckedAt, int progressCurrent, int progressTotal})> read() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('status') ?? const {};
    final at = (raw['lastCheckedAt'] as num?)?.toInt() ?? 0;
    return (
      enabled: raw['enabled'] == true,
      notifications: raw['notifications'] == true,
      scheduled: raw['scheduled'] == true,
      activeMode: raw['activeMode']?.toString() ?? 'cloud',
      operation: raw['operation']?.toString() ?? 'idle',
      days: (raw['days'] as num?)?.toInt() ?? 7,
      wifiOnly: raw['wifiOnly'] != false,
      lastStatus: raw['lastStatus']?.toString() ?? 'never',
      lastCheckedAt: at > 0 ? DateTime.fromMillisecondsSinceEpoch(at) : null,
      progressCurrent: (raw['progressCurrent'] as num?)?.toInt() ?? 0,
      progressTotal: (raw['progressTotal'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> setActiveMode(String mode) async {
    if (!const {'local', 'cloud', 'hybrid'}.contains(mode)) throw ArgumentError.value(mode, 'mode');
    // Owner transitions and preference changes must reach Android in call order.
    final write = _modeWrites.then((_) async {
      await _channel.invokeMethod<Map<Object?, Object?>>('activeMode', {'mode': mode});
    });
    _modeWrites = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    await write;
  }

  Future<void> requestNotifications() async {
    await _channel.invokeMethod<void>('requestNotifications');
  }

  Future<bool> cancelBackground() async =>
      await _channel.invokeMethod<bool>('cancelBackground') ?? false;

  Future<void> reportManualProgress(String stage, int current, int total) async {
    await _channel.invokeMethod<bool>('manualProgress', {
      'stage': stage, 'current': current, 'total': total,
    });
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

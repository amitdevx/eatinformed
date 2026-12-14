import 'package:eatinformed/services/catalog_sync_schedule.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('eatinformed/catalog_sync');

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null));

  test('reads actual scheduling status and sends the selected active mode', () async {
    String? mode;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'activeMode') mode = (call.arguments as Map)['mode'] as String;
      return {
        'enabled': true, 'scheduled': false, 'activeMode': 'cloud',
        'days': 7, 'wifiOnly': true, 'lastStatus': 'never',
      };
    });
    final status = await CatalogSyncSchedule.instance.read();
    expect(status.enabled, isTrue);
    expect(status.scheduled, isFalse);
    expect(status.activeMode, 'cloud');
    expect(status.days, 7);
    expect(status.wifiOnly, isTrue);
    await CatalogSyncSchedule.instance.setActiveMode('local');
    expect(mode, 'local');
  });

  test('rejects unsupported intervals before calling the platform', () async {
    await expectLater(CatalogSyncSchedule.instance.set(
      enabled: true, days: 2, wifiOnly: true), throwsArgumentError);
  });
}

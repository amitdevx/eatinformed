import 'package:eatinformed/services/catalog_lookup.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('eatinformed/catalog');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('barcode lookup preserves leading zeros and returns review flags', () async {
    String? submitted;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      submitted = (call.arguments as Map)['value'] as String;
      return {'code': submitted, 'requiresReview': true, 'source': 'catalog'};
    });
    final result = await CatalogLookup.instance.barcode('0000360054002');
    expect(submitted, '0000360054002');
    expect(result?['requiresReview'], isTrue);
  });

  test('invalid barcode does not invoke the native catalog', () async {
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls++;
      return null;
    });
    expect(await CatalogLookup.instance.barcode('not a barcode'), isNull);
    expect(calls, 0);
  });
}

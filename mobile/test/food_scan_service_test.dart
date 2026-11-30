import 'dart:io';

import 'package:eatinformed/services/food_scan_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late Directory directory;
  late File photo;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('eatinformed-scan-test-');
    photo = File('${directory.path}/label.jpg');
    await photo.writeAsBytes(img.encodeJpg(img.Image(width: 8, height: 8)));
  });

  tearDown(() async {
    FoodScanService.instance.testHandler = null;
    await directory.delete(recursive: true);
  });

  test('uses the same submission key and renders only server evidence', () async {
    final seenKeys = <String>[];
    FoodScanService.instance.testHandler = (image, key) async {
      expect(image, startsWith('data:image/jpeg;base64,'));
      seenKeys.add(key);
      return {
        'status': 'success',
        'scanId': 'a' * 64,
        'productName': 'Oats',
        'ingredients': ['Rolled oats'],
        'warnings': <String>[],
        'rating': 4.2,
        'nutrition': {
          'servingSizeLabel': '40 g',
          'nutrients': [
            {'nutrient': 'Energy', 'perServing': '150 kcal'},
          ],
        },
      };
    };
    const key = 'retry_same_photo_key_12345';
    final first = await FoodScanService.instance.scanImage(photo, idempotencyKey: key);
    final replay = await FoodScanService.instance.scanImage(photo, idempotencyKey: key);
    expect(seenKeys, [key, key]);
    expect(first.scanId, replay.scanId);
    expect(first.warnings, isEmpty);
    expect(first.healthRating, '4.2/5');
    expect(first.nutrition['Energy · per serving'], '150 kcal');
  });

  test('rejects unsuccessful or incomplete analysis without a saved result', () async {
    FoodScanService.instance.testHandler = (_, __) async => {
      'status': 'error',
      'error': 'The label was unreadable.',
    };
    await expectLater(FoodScanService.instance.scanImage(photo), throwsException);

    FoodScanService.instance.testHandler = (_, __) async => {
      'status': 'success',
      'productName': 'Missing server ID',
    };
    await expectLater(FoodScanService.instance.scanImage(photo), throwsException);
  });
}

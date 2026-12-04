import 'dart:io';
import 'dart:async';
import 'package:eatinformed/models/food_contracts.dart';

import 'package:eatinformed/services/food_scan_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image/image.dart' as img;
import 'package:eatinformed/services/food_auth_service.dart';

void main() {
  late Directory directory;
  late File photo;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('eatinformed-scan-test-');
    photo = File('${directory.path}/label.jpg');
    await photo.writeAsBytes(img.encodeJpg(img.Image(width: 8, height: 8)));
  });

  tearDown(() async {
    FoodScanService.instance.testHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
    FoodScanService.instance.testQuotaHandler = null;
    FoodAuthService.instance.testHandler = null;
    await directory.delete(recursive: true);
  });

  test('reads server quota values without hardcoding guest limits', () async {
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'test-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'quota-guest', 'isAnonymous': true},
    };
    FoodScanService.instance.testQuotaHandler = () async => {
      'status': 'success',
      'quota': {'remaining': 3, 'limit': 4, 'nextAvailableAt': null},
    };

    final quota = await FoodScanService.instance.loadQuota();

    expect(quota['remaining'], 3);
    expect(quota['limit'], 4);
  });

  test('late quota response is rejected after switching accounts', () async {
    FoodRepository.instance.reset();
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'test-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'quota-owner', 'isAnonymous': true},
    };
    await FoodAuthService.instance.ensureGuestSession();
    final response = Completer<Map<String, dynamic>>();
    final started = Completer<void>();
    FoodScanService.instance.testQuotaHandler = () {
      started.complete();
      return response.future;
    };
    final request = FoodScanService.instance.loadQuota();
    final rejected = expectLater(request, throwsException);
    await started.future;
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'other', isGuest: false));
    response.complete({
      'status': 'success',
      'quota': {'remaining': 4, 'limit': 4},
    });
    await rejected;
  });

  test('parses account history records and preserves label nutrition basis', () {
    final page = FoodScanService.parseHistoryPage({
      'items': [
        {
          'id': 'b' * 64,
          'timestamp': 1760000000000,
          'data': {
            'status': 'success',
            'productName': 'Oats',
            'ingredients': ['Rolled oats'],
            'warnings': <String>[],
            'allergenEvidence': {
              'containsStatements': ['Contains: milk and soy.'],
              'mayContainStatements': ['May contain peanuts.'],
              'status': 'partial',
            },
            'additives': <String>[],
            'rating': 4,
            'nutrition': {
              'servingSizeLabel': '40 g',
              'nutrients': [
                {'nutrient': 'Energy', 'perServing': '150 kcal'},
              ],
            },
          },
        },
      ],
      'nextCursor': 'c' * 64,
    });

    expect(page.scans, hasLength(1));
    expect(page.scans.single.scanId, 'b' * 64);
    expect(page.scans.single.isFixture, isFalse);
    expect(page.scans.single.containsStatements, ['Contains: milk and soy.']);
    expect(page.scans.single.mayContainStatements, ['May contain peanuts.']);
    expect(page.scans.single.allergenEvidenceStatus, 'partial');
    expect(page.scans.single.nutrition['Energy · per serving'], '150 kcal');
    expect(page.scans.single.nutrition['Serving size'], '40 g');
    expect(page.nextCursor, 'c' * 64);
  });

  test('missing allergen evidence remains unassessed', () {
    final result = FoodScanResult.fromJson({
      'scanId': 'd' * 64,
      'productName': 'Label',
      'scannedAt': DateTime.utc(2026).toIso8601String(),
    });

    expect(result.allergenEvidenceStatus, 'not_assessed');
  });

  test('scan decoder rejects a missing server identifier instead of inventing one', () {
    expect(
      () => FoodScanResult.fromJson({
        'productName': 'Unidentified label',
        'scannedAt': DateTime.utc(2026).toIso8601String(),
      }),
      throwsFormatException,
    );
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
        'allergenEvidence': {
          'containsStatements': ['Contains milk.'],
          'mayContainStatements': [],
          'status': 'readable',
        },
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
    expect(first.containsStatements, ['Contains milk.']);
    expect(first.healthRating, '4.2/5');
    expect(first.nutrition['Energy · per serving'], '150 kcal');
  });

  test('accepts valid image bytes when a gallery filename has no extension', () async {
    final extensionless = File('${directory.path}/gallery-image');
    await extensionless.writeAsBytes(img.encodeJpg(img.Image(width: 8, height: 8)));
    FoodScanService.instance.testHandler = (_, _) async => {
      'status': 'success',
      'scanId': 'c' * 64,
      'productName': 'Oats',
      'ingredients': ['Rolled oats'],
      'warnings': <String>[],
      'allergenEvidence': {'status': 'not_assessed'},
    };

    final result = await FoodScanService.instance.scanImage(extensionless);

    expect(result.scanId, 'c' * 64);
  });

  test('rejects unsuccessful or incomplete analysis without a saved result', () async {
    FoodScanService.instance.testHandler = (_, _) async => {
      'status': 'error',
      'code': 'internal_error',
      'operationState': 'complete',
      'error': 'This attempt failed and was finalized.',
    };
    await expectLater(
      FoodScanService.instance.scanImage(photo),
      throwsA(isA<FoodScanFailure>().having((failure) => failure.terminal, 'terminal', isTrue)),
    );

    FoodScanService.instance.testHandler = (_, _) async => {
      'status': 'error',
      'code': 'label_unreadable',
      'error': 'The label was unreadable.',
    };
    await expectLater(
      FoodScanService.instance.scanImage(photo),
      throwsA(isA<FoodScanFailure>().having((failure) => failure.terminal, 'terminal', isTrue)),
    );

    FoodScanService.instance.testHandler = (_, _) async => {
      'status': 'error',
      'code': 'scan_in_progress',
      'error': 'This scan is still processing.',
    };
    await expectLater(
      FoodScanService.instance.scanImage(photo),
      throwsA(isA<FoodScanFailure>().having((failure) => failure.terminal, 'terminal', isFalse)),
    );

    FoodScanService.instance.testHandler = (_, _) async => {
      'status': 'success',
      'productName': 'Missing server ID',
    };
    await expectLater(FoodScanService.instance.scanImage(photo), throwsException);
  });
}

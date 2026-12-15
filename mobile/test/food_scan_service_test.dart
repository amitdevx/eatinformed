import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_http_client.dart';
import 'package:eatinformed/theme/app_colors.dart';
import 'package:eatinformed/widgets/food_medal_shelf.dart';
import 'package:flutter/material.dart';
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

  test('vision keeps bounded original JPEG bytes and shrinks larger frames once', () {
    final small = img.Image(width: 40, height: 24);
    small.exif.imageIfd.orientation = 6;
    final original = img.encodeJpg(small);
    expect(prepareVisionPhoto(original), same(original));
    final large = img.encodeJpg(img.Image(width: 2560, height: 160));
    final frame = img.decodeJpg(prepareVisionPhoto(large))!;
    expect((frame.width, frame.height), (2048, 128));
  });

  test('normalizes plain and EXIF-rotated label images with the expected dimensions', () async {
    for (final orientation in [null, 6]) {
      final image = img.Image(width: 40, height: 24);
      image.exif.imageIfd.orientation = orientation;
      final file = File('${directory.path}/orientation-${orientation ?? 'plain'}.jpg');
      await file.writeAsBytes(img.encodeJpg(image));
      FoodScanService.instance.testHandler = (payload, _) async {
        final output = img.decodeJpg(base64Decode(payload.split(',').last));
        expect((output!.width, output.height), orientation == 6 ? (24, 40) : (40, 24));
        expect(output.exif.imageIfd.orientation ?? 1, 1);
        return {'status': 'success', 'scanId': 'e' * 64, 'productName': 'Label fixture'};
      };
      await FoodScanService.instance.scanImage(file);
    }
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

  test('derives additives identically for live and history scans using token boundaries', () async {
    FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
      'status': 'success',
      'token': 'additive-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'additive-guest', 'isAnonymous': true},
    };
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'additive-guest', isGuest: true));
    FoodScanService.instance.testHandler = (_, _) async => {
      'status': 'success',
      'scanId': 'e' * 64,
      'productName': 'Flavored Drink',
      'ingredients': ['Water', 'Carrageenan', 'E10'],
      'warnings': <String>[],
      'allergenEvidence': {'status': 'not_assessed'},
    };
    FoodScanService.instance.testHistoryHandler = (method, {cursor, id}) async => {
      'items': [
        {
          'id': 'e' * 64,
          'timestamp': 1760000000000,
          'data': {
            'status': 'success',
            'productName': 'Flavored Drink',
            'ingredients': ['Water', 'Carrageenan', 'E10'],
            'warnings': <String>[],
            'allergenEvidence': {'status': 'not_assessed'},
          },
        },
      ],
    };

    final live = await FoodScanService.instance.scanImage(photo);
    final history = await FoodScanService.instance.loadHistory();
    expect(live.additives, contains('Carrageenan'));
    expect(live.additives, isNot(contains('Tartrazine (Yellow 5)')));
    expect(history.scans.single.additives, live.additives);
  });

  testWidgets('FoodMedalShelf and detail sheet render without overflow at 2x text scale', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'shelf-ui', isGuest: true));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.dark]),
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(2.0)),
          child: const Scaffold(body: FoodMedalShelf()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Welcome'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Complete onboarding'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('FoodHttpClient reuses HttpClient connections and rejects oversized JSON responses', () async {
    FoodHttpClient.reset();
    var clientsCreated = 0;
    var responseBody = '{"ok":true}';

    await HttpOverrides.runZoned(() async {
      final first = await FoodHttpClient.requestJson(
        'GET',
        Uri.parse('https://example.test/one'),
        maxResponseBytes: 64,
      );
      final second = await FoodHttpClient.requestJson(
        'GET',
        Uri.parse('https://example.test/two'),
        maxResponseBytes: 64,
      );
      expect(first.body['ok'], isTrue);
      expect(second.body['ok'], isTrue);
      expect(clientsCreated, 1);

      responseBody = '{"big":"${'x' * 128}"}';
      await expectLater(
        FoodHttpClient.requestJson('GET', Uri.parse('https://example.test/big'), maxResponseBytes: 64),
        throwsA(isA<FormatException>()),
      );
    }, createHttpClient: (_) {
      clientsCreated++;
      return _FakeHttpClient(() => utf8.encode(responseBody));
    });
    FoodHttpClient.reset();
  });

  test('FoodHttpClient enforces one deadline even while response chunks arrive', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      FoodHttpClient.reset();
      await server.close(force: true);
    });
    server.listen((request) async {
      try {
        final response = request.response..bufferOutput = false;
        response.write('{"value":"');
        await response.flush();
        for (var i = 0; i < 12; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          response.write('a');
          await response.flush();
        }
        response.write('"}');
        await response.close();
      } on IOException {
        // The client may close while the fixture is still sending.
      }
    });

    await HttpOverrides.runWithHttpOverrides(() async {
      await expectLater(
        FoodHttpClient.requestJson(
          'GET',
          Uri.parse('http://127.0.0.1:${server.port}'),
          requestTimeout: const Duration(milliseconds: 180),
        ),
        throwsA(isA<TimeoutException>()),
      );
    }, _SocketHttpOverrides());
  });

  test('scanImage invalidates normalized image cache when file contents change cleanly', () async {
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'test-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'cache-guest', 'isAnonymous': true},
    };
    final payloads = <String>[];
    FoodScanService.instance.testHandler = (imageBase64, idempotencyKey) async {
      payloads.add(imageBase64);
      return {
        'status': 'success',
        'scanId': 'f' * 64,
        'productName': 'Scan ${payloads.length}',
        'rating': 4,
        'ingredients': ['Oats'],
        'warnings': <String>[],
        'additives': <String>[],
        'allergenEvidence': {'status': 'none'},
      };
    };

    await FoodScanService.instance.scanImage(photo, idempotencyKey: 'k1');
    final modified = img.Image(width: 24, height: 24);
    img.fill(modified, color: img.ColorRgb8(240, 120, 30));
    await photo.writeAsBytes(img.encodeJpg(modified), flush: true);
    await FoodScanService.instance.scanImage(photo, idempotencyKey: 'k2');

    expect(payloads, hasLength(2));
    expect(payloads[1], isNot(equals(payloads[0])));
  });

  test('structured nutrition basis, numeric ratings, and remote deletion reconciliation work cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'stage5-user', isGuest: false));
    final decoded = FoodScanService.decodeScanResult({
      'scanId': 'a' * 64,
      'productName': 'Granola',
      'rating': 0,
      'nutrition': {
        'servingSizeLabel': '45 g',
        'nutrients': [
          {'nutrient': 'Energy', 'perServing': '190 kcal', 'per100g': '422 kcal'},
        ],
      },
      'allergenEvidence': {'status': 'none'},
    });
    expect(decoded.ratingValue, 0.0);
    expect(decoded.healthRating, '0/5');
    expect(decoded.servingSizeLabel, '45 g');
    expect(decoded.structuredNutrition.single.per100g, '422 kcal');
    final roundtrip = FoodScanResult.fromJson(decoded.toJson());
    expect(roundtrip.ratingValue, 0.0);
    expect(roundtrip.structuredNutrition.single.perServing, '190 kcal');

    final olderPage2 = decoded.copyWith(scanId: 'b' * 64, scannedAt: DateTime.utc(2025, 1, 1));
    final page1Bottom = decoded.copyWith(scanId: 'f' * 64, scannedAt: DateTime.utc(2025, 1, 2));
    final imported = decoded.copyWith(scanId: 'c' * 64, isLocalImport: true, scannedAt: DateTime.utc(2025, 1, 3));
    final deletedRemotely = decoded.copyWith(scanId: 'd' * 64, scannedAt: DateTime.utc(2025, 1, 3, 12));
    final keptServer = decoded.copyWith(scanId: 'e' * 64, scannedAt: DateTime.utc(2025, 1, 4));
    FoodRepository.instance.addScans([olderPage2, page1Bottom, imported, deletedRemotely, keptServer], celebrate: false);
    FoodRepository.instance.applyServerHistoryPage(
      [keptServer, page1Bottom],
      replace: true,
      hasMore: true,
      totalScans: 3,
    );
    expect(FoodRepository.instance.scans.map((s) => s.scanId), containsAll([keptServer.scanId, page1Bottom.scanId, imported.scanId, olderPage2.scanId]));
    expect(FoodRepository.instance.scans.map((s) => s.scanId), isNot(contains(deletedRemotely.scanId)));
    FoodRepository.instance.applyServerHistoryPage(
      [keptServer, page1Bottom],
      replace: true,
      hasMore: false,
      totalScans: 2,
    );
    expect(FoodRepository.instance.scans.map((s) => s.scanId), containsAll([keptServer.scanId, page1Bottom.scanId, imported.scanId]));
    expect(FoodRepository.instance.scans.map((s) => s.scanId), isNot(contains(olderPage2.scanId)));
  });

  test('RE-028/RE-029/RE-030: rejects error/empty legacy rows, trims blank brand, preserves full detail on summary refresh', () async {
    SharedPreferences.setMockInitialValues({});
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'strict-history', isGuest: false));
    final page = FoodScanService.parseHistoryPage({
      'items': [
        {
          'id': '1' * 64,
          'timestamp': 1760000001000,
          'data': {'status': 'error', 'productName': 'Failed scan', 'error': 'upstream_timeout'},
        },
        {
          'id': '2' * 64,
          'timestamp': 1760000002000,
          'data': {'status': 'success', 'productName': 'Food label', 'brand': '   '},
        },
        {
          'id': '3' * 64,
          'timestamp': 1760000003000,
          'isSummary': true,
          'status': 'success',
          'productName': 'Almond Milk',
          'brand': '   ',
          'ingredientCount': 3,
          'warningCount': 1,
          'allergenEvidenceStatus': 'readable',
        },
      ],
    });
    expect(page.scans, hasLength(1));
    expect(page.scans.single.scanId, '3' * 64);
    expect(page.scans.single.normalizedBrand, isNull);
    expect(page.scans.single.effectiveIngredientCount, 3);
    expect(page.scans.single.effectiveWarningCount, 1);

    final full = FoodScanResult(
      scanId: '3' * 64,
      productName: 'Almond Milk',
      ingredients: const ['Water', 'Almonds', 'Sea salt'],
      scannedAt: DateTime.utc(2025, 10, 1),
    );
    FoodRepository.instance.mergeHistoryDetail(full);
    FoodRepository.instance.applyServerHistoryPage(page.scans, replace: true);
    expect(FoodRepository.instance.scans.single.isSummary, isFalse);
    expect(FoodRepository.instance.scans.single.ingredients, ['Water', 'Almonds', 'Sea salt']);
  });

  test('RE-026/RE-027: late scan does not mutate switched account and 5th scan celebrates once', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'user-a', isGuest: false, state: AccountState.signedIn));
    final expectedUid = repo.account.uid;
    final expectedGen = repo.accountGeneration;

    final scan1 = Completer<Map<String, dynamic>>();
    final scanStarted = Completer<void>();
    FoodScanService.instance.testHandler = (_, _) {
      scanStarted.complete();
      return scan1.future;
    };
    final pendingSubmission = FoodScanService.instance.submitScan(photo, idempotencyKey: 'switch-race');
    final expectRejected = expectLater(pendingSubmission, throwsException);
    await scanStarted.future;
    await repo.setAccount(const FoodAccount(uid: 'user-b', isGuest: false, state: AccountState.signedIn));
    scan1.complete({
      'status': 'success',
      'scanId': '4' * 64,
      'productName': 'Granola',
      'ingredients': ['Oats'],
      'totalScans': 1,
      'lifetimeScans': 5,
    });
    await expectRejected;
    expect(repo.serverTotalScans, isNull);
    expect(repo.getMilestones().where((m) => m.isEarned), isEmpty);

    // Late direct commit with stale owner UID/gen is also ignored.
    final fifthTime = DateTime.utc(2026, 2, 1);
    expect(
      repo.commitCompletedScan(
        FoodScanResult(scanId: '5' * 64, productName: '5th product', scannedAt: fifthTime),
        expectedUid: expectedUid,
        expectedGeneration: expectedGen,
        totalScans: 5,
        lifetimeScans: 5,
      ),
      isFalse,
    );

    // Active owner commits 5th scan atomically after prior first_scan -> unlocks label_master once with canonical server date.
    repo.applyServerMilestones({'first_scan': DateTime.utc(2026, 1, 1)});
    repo.milestoneUnlockNotifier.value = null;
    final committed = repo.commitCompletedScan(
      FoodScanResult(scanId: '5' * 64, productName: '5th product', scannedAt: fifthTime),
      expectedUid: 'user-b',
      expectedGeneration: repo.accountGeneration,
      totalScans: 5,
      lifetimeScans: 5,
      serverMilestones: {'label_master': fifthTime},
    );
    expect(committed, isTrue);
    expect(repo.getMilestones().firstWhere((m) => m.id == 'label_master').earnedAt, fifthTime);
    expect(repo.milestoneUnlockNotifier.value?.id, 'label_master');
  });

  test('R3-012/R3-015/R3-006: E500(ii) subtype precision, summary hasAdditives unknown vs false, and attemptThrottle parsing', () async {
    await FoodScanService.ensureAdditiveCatalogLoaded();
    final e500ii = FoodScanService.inspectAdditives(['Raising Agent (E500(ii))']);
    expect(e500ii.matchedEntries.map((e) => e.name), ['Sodium Hydrogen Carbonate (Baking Soda)']);
    expect(e500ii.unrecognizedCodes, isEmpty);

    final bareE500 = FoodScanService.inspectAdditives(['Raising Agent (E500)']);
    expect(bareE500.matchedEntries.map((e) => e.name), ['Sodium Carbonates']);

    final e160ai = FoodScanService.inspectAdditives(['Color E160a(i)']);
    expect(e160ai.unrecognizedCodes, ['E 160a(i)']);

    final summaryPage = FoodScanService.parseHistoryPage({
      'items': [
        {
          'id': '6' * 64,
          'timestamp': 1760000001000,
          'isSummary': true,
          'status': 'success',
          'productName': 'Soda',
          'ingredientCount': 2,
          'hasAdditives': true,
        },
        {
          'id': '7' * 64,
          'timestamp': 1760000002000,
          'isSummary': true,
          'status': 'success',
          'productName': 'Legacy Item',
          'ingredientCount': 2,
        },
      ],
    });
    final soda = summaryPage.scans.firstWhere((s) => s.productName == 'Soda');
    final legacy = summaryPage.scans.firstWhere((s) => s.productName == 'Legacy Item');
    expect(soda.summaryHasAdditives, isTrue);
    expect(soda.effectiveHasAdditives, isTrue);
    expect(legacy.summaryHasAdditives, isNull);
    expect(legacy.effectiveHasAdditives, isFalse);

    FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
      'status': 'success',
      'token': 'throttle-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'throttle-guest', 'isAnonymous': true},
    };
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'throttle-guest', isGuest: true));
    FoodScanService.instance.testQuotaHandler = () async => {
      'status': 'success',
      'quota': {'remaining': 4, 'limit': 4, 'nextAvailableAt': null},
      'customerQuota': {'remaining': 4, 'limit': 4, 'nextAvailableAt': null},
      'attemptThrottle': {'blocked': true, 'retryAfterSeconds': 120},
    };
    final status = await FoodScanService.instance.loadQuotaStatus();
    expect(status.customerQuota['limit'], 4);
    expect(status.customerQuota['remaining'], 4);
    expect(status.attemptThrottle?['blocked'], isTrue);
  });
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._body);
  final List<int> Function() _body;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _FakeHttpRequest(_body());
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpRequest implements HttpClientRequest {
  _FakeHttpRequest(this._responseBytes);
  final List<int> _responseBytes;
  @override
  final HttpHeaders headers = _FakeHttpHeaders();
  @override
  void add(List<int> data) {}
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
  @override
  Future<HttpClientResponse> close() async => _FakeHttpResponse(_responseBytes);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpResponse extends Stream<List<int>> implements HttpClientResponse {
  _FakeHttpResponse(this._bytes);
  final List<int> _bytes;
  @override
  int get statusCode => 200;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.fromIterable([_bytes]).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SocketHttpOverrides extends HttpOverrides {}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

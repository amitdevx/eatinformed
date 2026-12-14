import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/app/startup_coordinator.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/food_result_screen.dart';
import 'package:eatinformed/screens/moments_screen.dart';
import 'package:eatinformed/screens/onboarding_screen.dart';
import 'package:eatinformed/screens/scan_history_screen.dart';
import 'package:eatinformed/services/food_account_media.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/food_scan_service.dart';
import 'package:eatinformed/services/media_store.dart';
import 'package:eatinformed/state/app_settings.dart';
import 'package:eatinformed/state/moments_store.dart';
import 'package:eatinformed/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FaultInjectingPrefsStore extends SharedPreferencesStorePlatform {
  _FaultInjectingPrefsStore(this.delegate, {required this.shouldFailWrite});

  final SharedPreferencesStorePlatform delegate;
  final bool Function(String key) shouldFailWrite;

  @override
  Future<bool> clear() => delegate.clear();

  @override
  Future<Map<String, Object>> getAll() => delegate.getAll();

  @override
  Future<bool> remove(String key) => delegate.remove(key);

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (shouldFailWrite(key)) return Future<bool>.value(false);
    return delegate.setValue(valueType, key, value);
  }
}

class _FixedPickerPlatform extends ImagePickerPlatform {
  _FixedPickerPlatform(this.path);
  final String path;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile(path);
}

String _hexScanId(int n) => n.toRadixString(16).padLeft(64, '0');

FoodScanResult _buildScan(
  int index, {
  String name = 'Oat Cereal',
  List<String> ingredients = const ['Rolled oats'],
  int revision = 1,
  bool isSummary = false,
  String? imagePath,
  Map<String, dynamic>? labelDetails,
}) => FoodScanResult(
  scanId: _hexScanId(index),
  productName: name,
  brand: 'EatInformed',
  ingredients: ingredients,
  ratingValue: 4,
  novaGroup: 1,
  scannedAt: DateTime.utc(2026, 12, 9, 8, index),
  revision: revision,
  isSummary: isSummary,
  imagePath: imagePath,
  labelDetails: labelDetails,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDir;
  late SharedPreferencesStorePlatform basePrefsStore;
  late ImagePickerPlatform originalPicker;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('eatinformed-dec09-recheck-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => tempDir.path,
    );
    SharedPreferences.setMockInitialValues({});
    basePrefsStore = SharedPreferencesStorePlatform.instance;
    FlutterSecureStorage.setMockInitialValues({});
    originalPicker = ImagePickerPlatform.instance;
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
    FoodScanService.instance.testHandler = null;
    FoodScanService.instance.testEnrichHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
    FoodScanService.instance.testQuotaHandler = null;
    FoodAccountMedia.resetInMemoryStateForTest();
    await MediaStore.init();
    momentsStore.resetForTest();
  });

  tearDown(() async {
    SharedPreferencesStorePlatform.instance = basePrefsStore;
    ImagePickerPlatform.instance = originalPicker;
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
    FoodScanService.instance.testHandler = null;
    FoodScanService.instance.testEnrichHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
    FoodScanService.instance.testQuotaHandler = null;
    await FoodRepository.instance.reset();
    momentsStore.resetForTest();
    FoodAccountMedia.resetInMemoryStateForTest();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('D7-019/D7-022/D7-029: durable multi-panel evidence, unique panel keys, and quarantine review', (
    tester,
  ) async {
    final repo = FoodRepository.instance;
    const owner = FoodAccount(uid: 'panel-owner', isGuest: false, state: AccountState.signedIn);
    await repo.setAccount(owner);
    FlutterSecureStorage.setMockInitialValues({
      'auth_session': jsonEncode({
        'v': 1,
        'token': 'panel-tok',
        'uid': owner.uid,
        'isGuest': false,
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      }),
    });

    final jpgBytes = img.encodeJpg(img.Image(width: 24, height: 24));
    final tempPrimary = File('${tempDir.path}/tmp_primary.jpg')..writeAsBytesSync(jpgBytes);
    final tempNut1 = File('${tempDir.path}/tmp_nut1.jpg')..writeAsBytesSync(jpgBytes);
    final tempNut2 = File('${tempDir.path}/tmp_nut2.jpg')..writeAsBytesSync(jpgBytes);

    final scanId = _hexScanId(11);
    FoodScanService.instance.testHandler = (_, _) async => {
      'status': 'success',
      'scanId': scanId,
      'productName': 'Oat Granola',
      'ingredients': ['Oats'],
      'rating': 4,
      'labelDetails': {
        'version': 2,
        'revision': 1,
        'completeness': {'missingNutritionPanel': true, 'missingIngredients': false},
        'coverage': {'ingredients': 'readable', 'nutrition': 'not_seen'},
        'sourcePanels': [
          {'panelId': 'panel-p1', 'panelType': 'primary', 'revision': 1, 'imageStorage': 'local_only'},
        ],
      },
    };
    final submitted = await tester.runAsync(() => FoodScanService.instance.submitScan(tempPrimary));
    expect(submitted, isNotNull);
    expect(submitted!.result.imagePath, isNot(equals(tempPrimary.path)));
    expect(File(submitted.result.imagePath!).existsSync(), isTrue);

    // Deleting original temp picker file preserves durable copied primary photo.
    tempPrimary.deleteSync();
    expect(File(submitted.result.imagePath!).existsSync(), isTrue);

    var enrichIdx = 0;
    FoodScanService.instance.testEnrichHandler = (baseScanId, panelType, _, _) async {
      enrichIdx++;
      if (enrichIdx == 1) {
        return {
          'status': 'success',
          'scanId': baseScanId,
          'productName': 'Oat Granola',
          'ingredients': ['Oats'],
          'revision': 2,
          'panelQuarantined': false,
          'labelDetails': {
            'version': 2,
            'revision': 2,
            'completeness': {'missingNutritionPanel': false, 'missingIngredients': false},
            'coverage': {'ingredients': 'readable', 'nutrition': 'readable'},
            'sourcePanels': [
              {'panelId': 'panel-p1', 'panelType': 'primary', 'revision': 1},
              {'panelId': 'panel-n1', 'panelType': 'nutrition', 'revision': 2},
            ],
          },
        };
      }
      return {
        'status': 'success',
        'scanId': baseScanId,
        'productName': 'Oat Granola',
        'ingredients': ['Oats'],
        'revision': 3,
        'panelQuarantined': true,
        'labelDetails': {
          'version': 2,
          'revision': 3,
          'completeness': {'missingNutritionPanel': false, 'missingIngredients': false},
          'coverage': {'ingredients': 'readable', 'nutrition': 'readable'},
          'sourcePanels': [
            {'panelId': 'panel-p1', 'panelType': 'primary', 'revision': 1},
            {'panelId': 'panel-n1', 'panelType': 'nutrition', 'revision': 2},
            {'panelId': 'panel-n2', 'panelType': 'nutrition', 'revision': 3, 'quarantined': true},
          ],
          'multiPanelConflicts': [
            {
              'field': 'productName',
              'previousValue': 'Oat Granola',
              'incomingValue': 'Chocolate Candy',
              'panelId': 'panel-n2',
              'quarantined': true,
            },
          ],
        },
      };
    };

    final n1 = await tester.runAsync(
      () => FoodScanService.instance.enrichScanPanel(tempNut1, baseScanId: scanId, panelType: 'nutrition'),
    );
    expect(n1, isNotNull);
    tempNut1.deleteSync();
    final combinedPanels = <String, dynamic>{
      ...?(submitted.result.labelDetails?['localPanelImages'] as Map?)?.cast<String, dynamic>(),
      ...?(n1!.result.labelDetails?['localPanelImages'] as Map?)?.cast<String, dynamic>(),
    };
    final resultWithN1 = n1.result.copyWith(
      imagePath: submitted.result.imagePath,
      labelDetails: {...?n1.result.labelDetails, 'localPanelImages': combinedPanels},
    );
    expect(combinedPanels.keys, containsAll(['panel-p1', 'panel-n1']));

    // Pump FoodResultScreen and trigger a 2nd nutrition panel that gets quarantined.
    ImagePickerPlatform.instance = _FixedPickerPlatform(tempNut2.path);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: FoodResultScreen(result: resultWithN1),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll Evidence section into view so _refreshLocalPhotos finishes resolving disk files.
    final inspectBtn = find.textContaining('local label photo');
    await tester.scrollUntilVisible(find.textContaining('Source Evidence'), 300);
    for (var i = 0; i < 20 && inspectBtn.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(inspectBtn, 150);
    await tester.tap(inspectBtn);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNWidgets(2));

    // Verify direct handler with missingNutritionPanel/missingIngredients shows quarantined review flow properly.
    final resultMissingIng = resultWithN1.copyWith(
      labelDetails: {
        ...?resultWithN1.labelDetails,
        'completeness': {'missingNutritionPanel': true, 'missingIngredients': true},
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: FoodResultScreen(key: const ValueKey('missing-ing'), result: resultMissingIng),
      ),
    );
    await tester.pumpAndSettle();
    final addNutrition = find.text('Add nutrition panel photo');
    await tester.scrollUntilVisible(
      addNutrition,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tester.tap(addNutrition);
    await tester.pumpAndSettle();
    // Card confirmation ('Continue'), then screen credit disclosure ('Choose Photo ...').
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Choose').first);
    await tester.pumpAndSettle();
    // Pick gallery source (triggers compute + file copy inside enrichScanPanel)
    await tester.tap(find.byIcon(PhosphorIconsRegular.image));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.textContaining('quarantined without merging values').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
    expect(find.text('Merge Anyway'), findsNothing);
    expect(enrichIdx, 2); // One request per photo, including the quarantined panel.
    expect(repo.scans.first.ingredients, ['Oats']);
    expect(repo.scans.first.productName, 'Oat Granola');
    expect(repo.scans.first.labelDetails?['sourcePanels'].last['quarantined'], isTrue);
    expect(find.textContaining('quarantined without merging values'), findsOneWidget);
    expect(find.textContaining('cleanly'), findsNothing);
    expect(repo.scans.first.labelDetails?['localPanelImages']?.keys, containsAll(['panel-p1', 'panel-n1', 'panel-n2']));
  });

  testWidgets('UF-012/UF-013/D7-004..008: explicit Moments v1 adoption, guest promotion, and corrupt recovery', (
    tester,
  ) async {
    final m1 = File('${tempDir.path}/moment_legacy.jpg')..writeAsBytesSync(img.encodeJpg(img.Image(width: 8, height: 8)));
    final savedLegacyFile = await tester.runAsync(() => MediaStore.importFor('moment', m1.path));
    expect(savedLegacyFile, isNotNull);

    SharedPreferences.setMockInitialValues({
      MomentsStore.storageKey: jsonEncode([Moment(DateTime.utc(2026, 1, 1), savedLegacyFile!).toJson()]),
      MomentsStore.scopedStorageKey('member-a'): jsonEncode([
        {'bad': true},
        Moment(DateTime.utc(2026, 2, 1), savedLegacyFile).toJson(),
      ]),
    });

    await FoodRepository.instance.setAccount(
      const FoodAccount(uid: 'member-a', isGuest: false, state: AccountState.signedIn),
    );
    await tester.pumpWidget(MaterialApp(theme: AppTheme.dark, home: const MomentsScreen()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    // Corrupt entry surfaced cleanly while valid photo remains visible, and v1 adoption requires explicit tap.
    expect(find.textContaining('Skipped 1 damaged moment entries'), findsOneWidget);
    expect(find.text('Adopt to Account'), findsOneWidget);
    expect(momentsStore.hasLegacyMomentsToAdopt, isTrue);

    await tester.tap(find.text('Adopt to Account'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(momentsStore.hasLegacyMomentsToAdopt, isFalse);
    final prefsAfterAdopt = await SharedPreferences.getInstance();
    expect(prefsAfterAdopt.getString(MomentsStore.storageKey), isNull);

    // Unrelated account B sees zero leaked moments from A.
    await FoodRepository.instance.setAccount(
      const FoodAccount(uid: 'member-b', isGuest: false, state: AccountState.signedIn),
    );
    await momentsStore.ensureLoaded();
    expect(momentsStore.moments, isEmpty);

    // Local guest with Moments & durable panel evidence promotes cleanly to new server guest UID.
    await FoodRepository.instance.setAccount(FoodAccount.defaultGuest);
    final guestPhoto = File('${tempDir.path}/guest_m.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 8, height: 8)));
    expect(await tester.runAsync(() => momentsStore.addMoment(guestPhoto.path)), isTrue);
    final panelSrc = File('${tempDir.path}/guest_panel.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 8, height: 8)));
    final guestPanelPath = await tester.runAsync(
      () => FoodAccountMedia.persistScanPanelEvidence(
        uid: 'guest-local',
        scanId: _hexScanId(55),
        panelId: 'primary',
        sourcePath: panelSrc.path,
      ),
    );
    expect(guestPanelPath, isNotNull);
    FoodRepository.instance.addScan(_buildScan(
      55,
      imagePath: guestPanelPath,
      labelDetails: {
        'localPanelImages': {
          'primary': {'panelType': 'primary', 'path': guestPanelPath},
          'foreign': {'path': panelSrc.path},
        },
      },
    ));
    expect(await tester.runAsync(() => FoodAccountMedia.resolvePanelEvidence(
      uid: 'another-owner', scanId: _hexScanId(55), path: guestPanelPath!,
    )), isNull);


    FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
      'status': 'success',
      'token': 'promoted-guest-tok',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'server-guest-55', 'isAnonymous': true},
    };
    final destination = File('${tempDir.path}/food_panels/server-guest-55/${_hexScanId(55)}/primary.jpg');
    destination.parent.createSync(recursive: true);
    final collision = Link(destination.path)..createSync(panelSrc.path);
    await tester.runAsync(() => expectLater(
      FoodAuthService.instance.createGuestSession(), throwsA(isA<FileSystemException>()),
    ));
    expect(FoodRepository.instance.account.uid, 'guest-local');
    final interruptedPrefs = await SharedPreferences.getInstance();
    expect(interruptedPrefs.getString('food_pending_guest_adoption_uid'), 'server-guest-55');
    collision.deleteSync();
    destination.writeAsBytesSync([17, 42]);

    final recovered = await tester.runAsync(() => FoodAuthService.instance.restoreStartupAccount());
    expect(recovered?.account?.uid, 'server-guest-55');
    expect(recovered?.account?.state, AccountState.offline);
    expect(FoodRepository.instance.account.uid, 'server-guest-55');
    expect(momentsStore.ownerUid, 'server-guest-55');
    expect(momentsStore.moments.length, 1);
    final promotedPrefs = await SharedPreferences.getInstance();
    expect(promotedPrefs.getString(MomentsStore.scopedStorageKey('server-guest-55')), isNotNull);
    expect(promotedPrefs.getString(MomentsStore.scopedStorageKey('guest-local')), isNull);
    expect(promotedPrefs.getString('food_pending_guest_adoption_uid'), isNull);
    final expectedPath = '${destination.parent.path}/primary-guest.jpg';
    expect(destination.readAsBytesSync(), [17, 42]);
    expect(File(expectedPath).readAsBytesSync(), File(guestPanelPath!).readAsBytesSync());
    expect(File(expectedPath).existsSync(), isTrue);
    expect(File(guestPanelPath).existsSync(), isTrue);
    final promoted = FoodRepository.instance.scans.single;
    expect(promoted.imagePath, expectedPath);
    expect(promoted.labelDetails!['localPanelImages'], {
      'primary': {'panelType': 'primary', 'path': expectedPath},
    });
    expect(await tester.runAsync(() => FoodAccountMedia.resolvePanelEvidence(
      uid: 'server-guest-55', scanId: _hexScanId(55), path: expectedPath,
    )), isNotNull);
  });

  test('D7-012/D7-028: failed legacy scan and annotation migration preserves legacy blobs until complete commit', () async {
    const uid = 'legacy-fault-uid';
    final s1 = _buildScan(1, name: 'Scan One');
    final s2 = _buildScan(2, name: 'Scan Two');
    SharedPreferences.setMockInitialValues({
      'food_scans_$uid': jsonEncode([s1.toJson(), s2.toJson()]),
      'food_annotations_$uid': jsonEncode({
        s1.scanId: {'note': 'Note 1', 'fav': true},
        s2.scanId: {'note': 'Note 2', 'fav': false},
      }),
    });
    final baseDelegate = SharedPreferencesStorePlatform.instance;
    var failWrites = true;
    SharedPreferencesStorePlatform.instance = _FaultInjectingPrefsStore(
      baseDelegate,
      shouldFailWrite: (key) =>
          failWrites &&
          (key == 'flutter.food_scan_item_${uid}_${s2.scanId}' || key == 'flutter.food_ann_${uid}_${s2.scanId}'),
    );

    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: uid, isGuest: true));
    expect(repo.scans.length, 2);
    expect(repo.hasPendingLegacyMigration, isTrue);

    // Even after saving a 3rd scan or editing annotation while fault persists, legacy blobs MUST NOT be removed.
    repo.addScan(_buildScan(3, name: 'Scan Three'));
    repo.saveUserNote(s1.scanId, 'Updated 1');
    await repo.flushStorageForTest();
    final prefsDuringFault = await SharedPreferences.getInstance();
    expect(prefsDuringFault.getString('food_scans_$uid'), isNotNull);
    expect(prefsDuringFault.getString('food_annotations_$uid'), isNotNull);

    // Recover storage and persist -> ALL 4 scans and BOTH annotations materialize and legacy blobs clean up safely.
    failWrites = false;
    repo.addScan(_buildScan(4, name: 'Scan Four'));
    repo.saveUserNote(s2.scanId, 'Updated 2');
    await repo.flushStorageForTest();
    await repo.persistLocalSnapshot();
    final prefsAfterRecovery = await SharedPreferences.getInstance();
    expect(prefsAfterRecovery.getString('food_scans_$uid'), isNull);
    expect(prefsAfterRecovery.getString('food_annotations_$uid'), isNull);

    await repo.setAccount(FoodAccount.signedOut);
    await repo.setAccount(const FoodAccount(uid: uid, isGuest: true));
    expect(repo.scans.map((s) => s.productName), containsAll(['Scan One', 'Scan Two', 'Scan Three', 'Scan Four']));
    expect(repo.annotationFor(s1.scanId).userNote, 'Updated 1');
    expect(repo.annotationFor(s2.scanId).userNote, 'Updated 2');
  });

  testWidgets('MF-009/UF-025/AUD-006: clearLocalCache removes orphan item keys and summary search hydrates ingredients', (
    tester,
  ) async {
    const uid = 'history-search-owner';
    final s1 = _buildScan(21, name: 'Morning Oats', ingredients: const [], isSummary: true);
    final orphanId = _hexScanId(99);
    SharedPreferences.setMockInitialValues({
      'food_scan_item_${uid}_$orphanId': jsonEncode(_buildScan(99, name: 'Orphan').toJson()),
      'food_ann_${uid}_$orphanId': jsonEncode({'note': 'Keep annotation'}),
    });
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: uid, isGuest: false, state: AccountState.signedIn));
    FlutterSecureStorage.setMockInitialValues({
      'auth_session': jsonEncode({
        'v': 1,
        'token': 'hist-tok',
        'uid': uid,
        'isGuest': false,
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      }),
    });

    await repo.clearLocalCache();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('food_scan_item_${uid}_$orphanId'), isNull);
    expect(prefs.getString('food_ann_${uid}_$orphanId'), isNotNull);

    FoodScanService.instance.testHistoryHandler = (method, {cursor, id}) async {
      if (id == s1.scanId) {
        return {
          'item': {
            'id': s1.scanId,
            'productName': 'Morning Oats',
            'ingredients': ['Wholegrain Oats', 'Chicory Root'],
            'timestamp': 1800000000000,
            'revision': 1,
          },
        };
      }
      return {
        'nextCursor': null,
        'items': [
          {'id': s1.scanId, 'productName': 'Morning Oats', 'timestamp': 1800000000000, 'isSummary': true},
        ],
        'totalScans': 1,
        'historyEpoch': 1,
      };
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(body: ScanHistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Type ingredient query after last page (_nextCursor == null) -> scope notice stays visible!
    await tester.enterText(find.byType(TextField), 'chicory');
    await tester.pumpAndSettle();
    expect(find.textContaining('exclude full ingredients until loaded'), findsOneWidget);
    expect(find.text('Morning Oats'), findsNothing);

    await tester.tap(find.text('Search ingredients'));
    await tester.pumpAndSettle();
    expect(find.text('Morning Oats'), findsOneWidget);
  });

  testWidgets('UF-004/D7-015/D7-016/D7-011/UF-035/UF-005/D7-026: atomic hydration, post-reveal warmup, and explicit setup', (
    tester,
  ) async {
    // UF-004: listeners never see new uid before identity prefs (isCurrentAccountOnboarded) hydrate.
    const memberUid = 'atomic-member';
    SharedPreferences.setMockInitialValues({
      'food_account_state_$memberUid': jsonEncode({
        'allergies': {'items': ['Peanut']},
        'allergiesEdited': true,
        'onboarded': true,
      }),
    });
    final repo = FoodRepository.instance;
    final observedStates = <(String, bool, List<String>)>[];
    void listener() =>
        observedStates.add((repo.account.uid, repo.isCurrentAccountOnboarded, List<String>.from(repo.allergies.items)));
    repo.addListener(listener);
    await repo.setAccount(const FoodAccount(uid: memberUid, isGuest: false, state: AccountState.signedIn), loadHistory: false);
    repo.removeListener(listener);
    expect(observedStates, isNotEmpty);
    expect(observedStates.first.$1, memberUid);
    expect(observedStates.first.$2, isTrue);
    expect(observedStates.first.$3, ['Peanut']);

    // D7-015/D7-016: optional post-reveal warmup never runs during 680ms reveal and runs once after overlay removal.
    var warmupCalls = 0;
    final initCompleter = Completer<StartupReadinessOutcome>();
    await tester.pumpWidget(
      EatInformedApp(
        initializeTyped: (_) => initCompleter.future,
        onPostRevealWarmup: () => warmupCalls++,
        destinationBuilder: (context, onReady, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) => onReady());
          return const Scaffold(body: Text('WarmupDest'));
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    initCompleter.complete(const StartupReadinessOutcome.ready());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(warmupCalls, 0);
    await tester.pumpAndSettle();
    expect(warmupCalls, 1);
    await tester.pumpWidget(const SizedBox.shrink());

    // D7-011: account entry follows the explicit mode choice and keeps setup locked.
    await repo.setAccount(FoodAccount.signedOut);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.dark, home: const OnboardingScreen(initialStep: 2)));
    await tester.pumpAndSettle();
    expect(find.text('STEP 3 OF 7'), findsOneWidget);

    // UF-005/UF-007: online guest revocation caught on boot, offline error keeps guest identity.
    FlutterSecureStorage.setMockInitialValues({
      'auth_session': jsonEncode({
        'v': 1,
        'token': 'guest-revoked-tok',
        'uid': 'guest-revoked',
        'isGuest': true,
        'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'food_guest_profile_guest-revoked',
      jsonEncode({'name': 'Saved Guest', 'handle': 'savedguest', 'photoUrl': ''}),
    );
    FoodAuthService.instance.testProfileHandler = (method, token, _) async =>
        throw const MobileAuthHttpException(503, 'Offline', code: 'unavailable');
    final offlineGuest = await FoodAuthService.instance.restoreAccount();
    expect(offlineGuest.status, AuthRestoreStatus.restored);
    expect(offlineGuest.account?.state, AccountState.offline);
    expect(offlineGuest.account?.name, 'Saved Guest');

    FoodAuthService.instance.testProfileHandler = (method, token, _) async =>
        throw const MobileAuthHttpException(401, 'Revoked', code: 'invalid_credentials');
    final revokedGuest = await FoodAuthService.instance.restoreAccount();
    expect(revokedGuest.status, AuthRestoreStatus.noSession);
    expect(revokedGuest.wasRevoked, isTrue);

    // UF-035: explicit server onboarded: false does not skip onboarding just because allergens exist.
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'email-tok',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {
        'uid': 'email-not-onboarded',
        'email': 'new@example.test',
        'isAnonymous': false,
        'onboarded': false,
        'allergens': ['Peanut'],
      },
    };
    await FoodAuthService.instance.authenticateWithEmail(email: 'new@example.test', password: 'password123', isSignUp: false);
    expect(repo.isCurrentAccountOnboarded, isFalse);

    // D7-026: typed AppRoute parses canonical and compatibility alias routes accurately.
    expect(AppRoute.parse('home'), AppRoute.home);
    expect(AppRoute.parse('progress'), AppRoute.history);
    expect(AppRoute.parse('exercises'), AppRoute.additives);
    expect(AppRoute.parse('settings'), AppRoute.passport);
    expect(AppRoute.parse('preferences/data'), AppRoute.preferences);
  });
}

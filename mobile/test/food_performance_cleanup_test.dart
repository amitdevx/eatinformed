import 'dart:convert';
import 'dart:io';

import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/app/startup_coordinator.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/models/profile.dart';
import 'package:eatinformed/services/backup_zip.dart';
import 'package:eatinformed/services/food_account_media.dart';
import 'package:eatinformed/services/food_backup.dart';
import 'package:eatinformed/services/legacy_migration.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/services/media_store.dart';
import 'package:eatinformed/state/app_settings.dart';
import 'package:eatinformed/state/moments_store.dart';
import 'package:eatinformed/widgets/brand_wordmark.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _TrackingPrefsStore extends SharedPreferencesStorePlatform {
  _TrackingPrefsStore(this.delegate, {this.failKeyPrefix});

  final SharedPreferencesStorePlatform delegate;
  final String? failKeyPrefix;
  final List<String> writtenKeys = [];

  @override
  Future<bool> clear() => delegate.clear();

  @override
  Future<Map<String, Object>> getAll() => delegate.getAll();

  @override
  Future<bool> remove(String key) => delegate.remove(key);

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (failKeyPrefix != null && key.startsWith('flutter.${failKeyPrefix!}')) {
      return Future<bool>.value(false);
    }
    writtenKeys.add(key);
    return delegate.setValue(valueType, key, value);
  }
}

String _hexId(int i) => i.toRadixString(16).padLeft(64, '0');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('eatinformed-perf-test-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProvider,
      (call) async => tempDir.path,
    );
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await MediaStore.init();
    momentsStore.resetForTest();
  });

  tearDown(() async {
    FoodAccountMedia.resetInMemoryStateForTest();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Profile omits synthetic GymMane biometric defaults while reading legacy values', () {
    final clean = Profile();
    final json = clean.toJson();
    expect(json.containsKey('sex'), isFalse);
    expect(json.containsKey('age'), isFalse);
    expect(json.containsKey('h'), isFalse);
    expect(json.containsKey('w'), isFalse);
    expect(json.containsKey('act'), isFalse);
    expect(json.containsKey('goal'), isFalse);

    final legacy = Profile.fromJson({'name': 'Sam', 'sex': 'female', 'age': 31, 'w': 62});
    expect(legacy.toJson()['sex'], 'female');
    expect(legacy.toJson()['age'], 31);
    expect(legacy.toJson()['w'], 62.0);
  });

  test(
    'LegacyMigration migrates gymmane_v1 atomically, is idempotent, and preserves on write failure',
    () async {
      final legacyPayload = jsonEncode({
        'profile': {'name': 'Athlete', 'badge': 'gold'},
        'theme': 'amoled',
        'onboarded': true,
        'language': 'es',
        'moments': [
          {'d': '2026-01-01T12:00:00.000Z', 'f': 'moment_1.jpg'},
        ],
        'routines': [
          {'id': 'r1', 'name': 'Push'},
        ],
      });

      // Write failure aborts migration and preserves gymmane_v1.
      SharedPreferences.setMockInitialValues({'gymmane_v1': legacyPayload});
      final originalStore = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _TrackingPrefsStore(
        originalStore,
        failKeyPrefix: LegacyMigration.settingsKey,
      );
      try {
        final prefs = await SharedPreferences.getInstance();
        expect(await LegacyMigration.migrateIfNeeded(prefs), isFalse);
        expect(prefs.getString('gymmane_v1'), legacyPayload);
        expect(prefs.getString(LegacyMigration.journalKey), 'pending:1');
      } finally {
        SharedPreferencesStorePlatform.instance = originalStore;
      }

      // Successful migration writes split keys cleanly, deletes gymmane_v1, and skips on rerun.
      SharedPreferences.setMockInitialValues({'gymmane_v1': legacyPayload});
      await appSettings.loadFastBoot();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('gymmane_v1'), isNull);
      expect(prefs.getString(LegacyMigration.journalKey), 'done:1');
      expect(appSettings.themePref, 'amoled');
      expect(appSettings.language, 'es');
      expect(appSettings.onboarded, isTrue);
      expect(appSettings.profile.name, 'Shopper'); // Neutralizes legacy 'Athlete' placeholder.
      expect(LegacyMigration.loadLegacyArchive(prefs)['routines'], isNotEmpty);

      await momentsStore.ensureLoaded();
      expect(momentsStore.moments.single.file, 'moment_1.jpg');

      expect(await LegacyMigration.migrateIfNeeded(prefs), isFalse);
    },
  );

  test('FoodRepository uses incremental keyed storage, lazy detail hydration, and cached views', () async {
    final repo = FoodRepository.instance;
    await repo.reset();
    await repo.setAccount(const FoodAccount(uid: 'inc-user', isGuest: false, state: AccountState.signedIn));

    final originalStore = SharedPreferencesStorePlatform.instance;
    final tracker = _TrackingPrefsStore(originalStore);
    SharedPreferencesStorePlatform.instance = tracker;
    addTearDown(() => SharedPreferencesStorePlatform.instance = originalStore);

    final scan1 = FoodScanResult(
      scanId: _hexId(1),
      productName: 'Oat Milk',
      brand: 'Oatly',
      ingredients: const ['Water', 'Oats', 'Rapeseed oil'],
      additives: const ['E340'],
      labelDetails: const {'schemaVersion': 2, 'notes': 'Full payload 1'},
      scannedAt: DateTime.utc(2026, 2, 1, 10),
    );
    final scan2 = FoodScanResult(
      scanId: _hexId(2),
      productName: 'Plain Yogurt',
      brand: 'Fage',
      ingredients: const ['Milk', 'Live cultures'],
      labelDetails: const {'schemaVersion': 2, 'notes': 'Full payload 2'},
      scannedAt: DateTime.utc(2026, 2, 2, 10),
    );

    repo.addScans([scan1, scan2], celebrate: false);
    await repo.persistLocalSnapshot();
    tracker.writtenKeys.clear();

    // Cached unmodifiable list identity holds until scan list changes.
    expect(identical(repo.scans, repo.scans), isTrue);
    expect(identical(repo.favoriteScans, repo.favoriteScans), isTrue);

    // Updating a single annotation writes ONLY that scan's annotation key.
    repo.toggleFavorite(scan1.scanId);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(tracker.writtenKeys, contains('flutter.food_ann_inc-user_${scan1.scanId}'));
    expect(tracker.writtenKeys.any((k) => k.contains('food_scans_inc-user')), isFalse);
    expect(tracker.writtenKeys.any((k) => k.contains('food_scan_index_inc-user')), isFalse);

    // Updating scan 1 detail writes ONLY scan 1 item (scan 2 stays untouched).
    tracker.writtenKeys.clear();
    repo.mergeHistoryDetail(scan1.copyWith(brand: 'Oatly Updated'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(tracker.writtenKeys, contains('flutter.food_scan_item_inc-user_${scan1.scanId}'));
    expect(tracker.writtenKeys.any((k) => k.contains(scan2.scanId)), isFalse);

    // Cold reload reads compact index first, then lazily hydrates details on demand.
    await repo.load();
    expect(repo.scans.length, 2);
    expect(repo.favoriteScans.length, 1);
    final hydrated = await repo.ensureScanDetailLoaded(scan2.scanId);
    expect(hydrated?.ingredients, ['Milk', 'Live cultures']);
    expect(hydrated?.labelDetails?['notes'], 'Full payload 2');

    // Full backup export hydrates all items losslessly.
    await repo.hydrateAllDetails();
    final exported = exportFoodBackup(repo);
    expect((exported['scans'] as List).length, 2);
  });

  test('FoodAccountMedia restores avatar and cover across fresh-process same-UID cold start', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    await appSettings.loadFastBoot();

    await FoodAccountMedia.switchTo('returning-user');
    appSettings.setProfilePhoto(Uint8List.fromList([11, 22, 33]));
    appSettings.setProfileBanner(Uint8List.fromList([44, 55, 66]));
    await FoodAccountMedia.persistCurrent();

    // Simulate process restart: clear memory state & cached image bytes while keeping disk/prefs.
    appSettings.applyFromMap({});
    FoodAccountMedia.resetInMemoryStateForTest();
    expect(appSettings.profilePhoto, isNull);
    expect(appSettings.profileBanner, isNull);

    final repo = FoodRepository.instance;
    const owner = FoodAccount(uid: 'returning-user', isGuest: true);
    await repo.setAccount(owner, loadHistory: false);
    await FoodAccountMedia.prepareStartup(owner.uid, adoptLegacy: false);
    expect(appSettings.profilePhoto, isNull);
    expect(appSettings.profileBanner, isNull);
    await FoodAccountMedia.persistCurrent();
    await FoodAccountMedia.hydratePreparedStartup();
    expect(appSettings.profilePhoto, [11, 22, 33]);
    expect(appSettings.profileBanner, [44, 55, 66]);

    const nextOwner = FoodAccount(uid: 'another-media-owner', isGuest: true);
    await repo.setAccount(nextOwner, loadHistory: false);
    await FoodAccountMedia.prepareStartup(nextOwner.uid, adoptLegacy: false);
    expect(appSettings.profilePhoto, isNull);
    expect(appSettings.profileBanner, isNull);
    await repo.setAccount(owner, loadHistory: false);
    await FoodAccountMedia.hydratePreparedStartup();
    expect(appSettings.profilePhoto, isNull);
    expect(appSettings.profileBanner, isNull);
    await FoodAccountMedia.switchTo(owner.uid);
    expect(appSettings.profilePhoto, [11, 22, 33]);
    expect(appSettings.profileBanner, [44, 55, 66]);
  });

  test(
    'AppSettings persists only when dirty and keeps navigation aliases isolated from look rebuilds',
    () async {
      SharedPreferences.setMockInitialValues({});
      final originalStore = SharedPreferencesStorePlatform.instance;
      final tracker = _TrackingPrefsStore(originalStore);
      SharedPreferencesStorePlatform.instance = tracker;
      addTearDown(() => SharedPreferencesStorePlatform.instance = originalStore);

      await appSettings.loadFastBoot();
      tracker.writtenKeys.clear();

      // Idle lifecycle flush writes nothing when not dirty.
      expect(await appSettings.persistIfDirty(), isTrue);
      expect(tracker.writtenKeys, isEmpty);

      // Navigation changes do not bump lookRevision or mark settings dirty.
      final beforeLook = appSettings.lookRevision.value;
      appSettings.pushRoute('progress');
      expect(appSettings.route, 'history');
      appSettings.pushRoute('exercises');
      expect(appSettings.route, 'additives');
      appSettings.pushRoute('settings');
      expect(appSettings.route, 'passport');
      expect(appSettings.lookRevision.value, beforeLook);
      expect(await appSettings.persistIfDirty(), isTrue);
      expect(tracker.writtenKeys, isEmpty);

      // Changing theme marks dirty and persists once, then clears dirty flag.
      appSettings.setThemePref('amoled');
      expect(appSettings.lookRevision.value, beforeLook + 1);
      expect(await appSettings.persistIfDirty(), isTrue);
      expect(tracker.writtenKeys, contains('flutter.${LegacyMigration.settingsKey}'));
      tracker.writtenKeys.clear();
      expect(await appSettings.persistIfDirty(), isTrue);
      expect(tracker.writtenKeys, isEmpty);
    },
  );

  test('Backup ZIP restores staged scan data and device preferences', () async {
    final repo = FoodRepository.instance;
    await repo.reset();
    await repo.setAccount(const FoodAccount(uid: 'zip-user', isGuest: true));
    appSettings.setThemePref('dark');
    repo.setAllergies(const FoodAllergies(items: ['Peanuts']));
    repo.addScans([
      FoodScanResult(
        scanId: _hexId(9),
        productName: 'Peanut Bar',
        ingredients: const ['Dates', 'Peanuts'],
        scannedAt: DateTime.utc(2026, 3, 1),
      ),
    ], celebrate: false);
    await repo.persistLocalSnapshot();

    final zip = await buildBackupZip();
    expect(isValidBackupZip(zip), isTrue);

    repo.setAllergies(const FoodAllergies());
    appSettings.setThemePref('light');
    expect(await restoreBackupZip(zip), isTrue);
    expect(appSettings.themePref, 'dark');
    expect(repo.allergies.items, ['Peanuts']);
    expect(repo.scans.single.productName, 'Peanut Bar');
  });

  testWidgets('BrandWordmark bounds painter caches cleanly across many viewport sizes', (tester) async {
    final controller = AnimationController(vsync: tester, duration: BrandRevealTimings.totalDuration);
    addTearDown(controller.dispose);

    for (var i = 0; i < 22; i++) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 180 + i * 15.0,
                height: 400 + i * 10.0,
                child: BrandWordmark(animation: controller),
              ),
            ),
          ),
        ),
      );
    }
    expect(find.byType(BrandWordmark), findsOneWidget);
  });

  testWidgets('Root EatInformedApp does not rebuild on unrelated repository/navigation notifications', (
    tester,
  ) async {
    await appSettings.loadFastBoot();
    appSettings.onboarded = true;
    final coordinator = StartupCoordinator(initialize: (_) async => const StartupReadinessOutcome.ready());
    addTearDown(coordinator.dispose);

    var lookNotifications = 0;
    void countLook() => lookNotifications++;
    appSettings.lookRevision.addListener(countLook);
    addTearDown(() => appSettings.lookRevision.removeListener(countLook));

    await tester.pumpWidget(
      EatInformedApp(
        coordinator: coordinator,
        destinationBuilder: (_, onFirstFrame, _) => Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) => onFirstFrame());
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 950));

    final baseline = lookNotifications;
    appSettings.goScanHistory();
    appSettings.goAdditives();
    FoodRepository.instance.addScan(
      FoodScanResult(scanId: _hexId(42), productName: 'Test Item', scannedAt: DateTime.utc(2026, 4, 1)),
    );
    await tester.pump();
    expect(lookNotifications, baseline);
  });
}

import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_account_media.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:typed_data';
import 'dart:io';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory mediaDirectory;
  setUp(() async {
    mediaDirectory = await Directory.systemTemp.createTemp('eatinformed-media-test-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async => mediaDirectory.path);
  });
  tearDown(() async {
    await FoodAccountMedia.persistCurrent().catchError((Object _) {});
    if (await mediaDirectory.exists()) {
      await mediaDirectory.delete(recursive: true);
    }
  });

  test('signed-out navigation cannot silently create a guest session or award Welcome', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(FoodAccount.signedOut);
    var guestRequests = 0;
    FoodAuthService.instance.testHandler = (body, {guestToken}) async {
      guestRequests++;
      throw StateError('Unexpected auth request');
    };
    addTearDown(() => FoodAuthService.instance.testHandler = null);

    await expectLater(FoodAuthService.instance.ensureGuestSession(), throwsException);
    expect(guestRequests, 0);
    await repo.markWelcome();
    expect(repo.getMilestones().firstWhere((m) => m.id == 'welcome').isEarned, isFalse);
  });

  test('Welcome and First Scan awards stay account scoped and ignore duplicates', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'medal-alice', isGuest: false));
    await repo.markWelcome();
    expect(repo.getMilestones().firstWhere((m) => m.id == 'welcome').isEarned, isTrue);
    expect(repo.getMilestones().firstWhere((m) => m.id == 'first_scan').isEarned, isFalse);
    final scan = FoodScanResult(
      scanId: 'd' * 64,
      productName: 'Test label',
      scannedAt: DateTime.utc(2026, 12, 1),
    );
    expect(repo.addScan(scan), isTrue);
    final firstEarnedAt = repo.getMilestones().firstWhere((m) => m.id == 'first_scan').earnedAt;
    expect(repo.addScan(scan), isFalse);
    expect(repo.getMilestones().firstWhere((m) => m.id == 'first_scan').earnedAt, firstEarnedAt);
    await repo.persistLocalSnapshot();

    await repo.setAccount(const FoodAccount(uid: 'medal-bob', isGuest: false));
    expect(repo.getMilestones().every((m) => !m.isEarned), isTrue);
    await repo.setAccount(const FoodAccount(uid: 'medal-alice', isGuest: false));
    expect(repo.getMilestones().firstWhere((m) => m.id == 'welcome').isEarned, isTrue);
    expect(repo.getMilestones().firstWhere((m) => m.id == 'first_scan').earnedAt, firstEarnedAt);
  });

  test('local scans and allergies stay with their account UID', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    const alice = FoodAccount(uid: 'alice', isGuest: false);
    const bob = FoodAccount(uid: 'bob', isGuest: false);
    await repo.setAccount(alice);
    repo.setAllergies(const FoodAllergies(items: ['Milk']));
    repo.addScan(
      FoodScanResult(scanId: 'a' * 64, productName: 'Oats', scannedAt: DateTime.utc(2026, 11, 30)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    await repo.setAccount(bob);
    expect(repo.scans, isEmpty);
    expect(repo.allergies.items, isEmpty);
    repo.setAllergies(const FoodAllergies(items: ['Soy']));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    await repo.setAccount(alice);
    expect(repo.scans.single.productName, 'Oats');
    expect(repo.allergies.items, ['Milk']);
    await repo.setAccount(bob);
    expect(repo.scans, isEmpty);
    expect(repo.allergies.items, ['Soy']);
  });

  test('Passport avatar and cover do not follow an account switch', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.setProfilePhoto(Uint8List.fromList([1, 2, 3]));
    fit.setProfileBanner(Uint8List.fromList([4, 5, 6]));
    await FoodAccountMedia.switchTo('media-alice');
    expect(fit.profilePhoto, [1, 2, 3]);
    expect(fit.profileBanner, [4, 5, 6]);
    await Future.wait([
      FoodAccountMedia.switchTo('media-bob'),
      FoodAccountMedia.switchTo('media-alice'),
    ]);
    expect(fit.profilePhoto, [1, 2, 3]);
    expect(fit.profileBanner, [4, 5, 6]);
    await FoodAccountMedia.switchTo('media-bob');
    expect(fit.profilePhoto, isNull);
    expect(fit.profileBanner, isNull);
  });

  test('guest reset completes only after account-scoped food data is removed', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'reset-guest', isGuest: true));
    repo.setAllergies(const FoodAllergies(items: ['Milk']));
    repo.addScan(
      FoodScanResult(scanId: 'b' * 64, productName: 'Milk label', scannedAt: DateTime.utc(2026, 12, 1)),
    );
    await repo.persistLocalSnapshot();
    await repo.reset();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('food_scans_reset-guest'), isNull);
    expect(prefs.getString('food_allergies_reset-guest'), isNull);
    expect(prefs.getString('food_milestones_reset-guest'), isNull);
    expect(prefs.getBool('food_allergies_edited_reset-guest'), isNull);
  });

  test('guest profile reset clears the original guest UID before signing out', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'original-guest', isGuest: true));
    repo.setAllergies(const FoodAllergies(items: ['Soy']));
    repo.addScan(
      FoodScanResult(scanId: 'c' * 64, productName: 'Soy label', scannedAt: DateTime.utc(2026, 12, 1)),
    );
    await repo.persistLocalSnapshot();

    await FoodAuthService.instance.resetGuestProfile();
    final prefs = await SharedPreferences.getInstance();
    expect(repo.account.state, AccountState.signedOut);
    expect(prefs.getString('food_scans_original-guest'), isNull);
    expect(prefs.getString('food_allergies_original-guest'), isNull);
    expect(prefs.getString('food_milestones_original-guest'), isNull);
  });

  test('account media files avoid duplicating base64 photo and banner in FitState JSON', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    await FoodAccountMedia.switchTo('file-only-user');
    fit.setProfilePhoto(Uint8List.fromList([7, 8, 9]));
    fit.setProfileBanner(Uint8List.fromList([10, 11, 12]));

    final serializedProfile = fit.toJson()['profile'] as Map<String, dynamic>;
    expect(serializedProfile.containsKey('photo'), isFalse);
    expect(serializedProfile.containsKey('banner'), isFalse);
  });

  test('account onboarding flag does not leak to a different account', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'onboarded-a', isGuest: false, state: AccountState.signedIn));
    await repo.markAccountOnboarded();
    expect(repo.isCurrentAccountOnboarded, isTrue);

    await repo.setAccount(const FoodAccount(uid: 'fresh-b', isGuest: false, state: AccountState.signedIn));
    expect(repo.isCurrentAccountOnboarded, isFalse);
  });

  test('cloud milestones preserve earliest dates and lifetimeScans survives deletion', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'cloud-awards', isGuest: false, state: AccountState.signedIn));

    final remoteDate = DateTime.utc(2025, 6, 1);
    repo.applyServerMilestones({'welcome': remoteDate, 'grocery_pro': DateTime.utc(2025, 6, 5)});
    expect(repo.getMilestones().firstWhere((m) => m.id == 'welcome').earnedAt, remoteDate);
    expect(repo.getMilestones().firstWhere((m) => m.id == 'label_master').isEarned, isTrue);

    repo.updateServerScanCounts(totalScans: 1, lifetimeScans: 5);
    expect(repo.serverTotalScans, 1);
    expect(repo.serverLifetimeScans, 5);

    repo.milestoneUnlockNotifier.value = null;
    await repo.setAccount(const FoodAccount(uid: 'celebrate-user', isGuest: false, state: AccountState.signedIn));
    await repo.markWelcome();
    expect(repo.milestoneUnlockNotifier.value?.id, 'welcome');
  });

  test('RE-037/RE-038: atomic food_account_state snapshot and 250-scan memory cap work cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'atomic-user', isGuest: false, state: AccountState.signedIn));
    repo.setAllergies(const FoodAllergies(items: ['Peanuts', 'Soy']));
    await repo.markAccountOnboarded();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('food_account_state_atomic-user'), isNotNull);

    final many = [
      for (int i = 0; i < 260; i++)
        FoodScanResult(
          scanId: i.toRadixString(16).padLeft(64, '0'),
          productName: 'Item $i',
          scannedAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: i)),
        ),
    ];
    repo.addScans(many, celebrate: false, evaluateMilestones: false);
    expect(repo.scans.length, 250);
  });
}

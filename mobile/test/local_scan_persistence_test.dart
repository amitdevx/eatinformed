import 'package:eatinformed/models/food_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await FoodRepository.instance.setAccount(FoodAccount.signedOut);
  });

  test('local commit returns only after owned detail and index are written', () async {
    const uid = 'local-0123456789abcdef0123456789abcdef';
    await FoodRepository.instance.setAccount(const FoodAccount(uid: uid,
        isGuest: true, state: AccountState.guest));
    final generation = FoodRepository.instance.accountGeneration;
    final scan = FoodScanResult(scanId: 'a' * 64, productName: 'Observed oats',
        storageOrigin: 'device', analysisEngine: 'local', scannedAt: DateTime.utc(2026, 12, 14));
    expect(await FoodRepository.instance.commitLocalScan(scan,
        expectedUid: uid, expectedGeneration: generation), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('food_scan_item_${uid}_${scan.scanId}'), isNotNull);
    expect(prefs.getString('food_scan_index_$uid'), contains(scan.scanId));
  });

  test('saved local summary hydrates its detail without a server request', () async {
    const uid = 'local-0123456789abcdef0123456789abcdef';
    const account = FoodAccount(uid: uid, isGuest: true, state: AccountState.guest);
    await FoodRepository.instance.setAccount(account);
    final scan = FoodScanResult(scanId: 'f' * 64, productName: 'Observed label',
        ingredients: const ['Oats', 'Milk'], storageOrigin: 'device', analysisEngine: 'local',
        scannedAt: DateTime.utc(2026, 12, 14));
    expect(await FoodRepository.instance.commitLocalScan(scan,
        expectedUid: uid, expectedGeneration: FoodRepository.instance.accountGeneration), isTrue);
    await FoodRepository.instance.setAccount(FoodAccount.signedOut);
    await FoodRepository.instance.setAccount(account);
    final summary = FoodRepository.instance.scans.single;
    expect(summary.isDeviceOnly, isTrue);
    expect(summary.ingredients, isEmpty);
    final full = await FoodRepository.instance.ensureScanDetailLoaded(summary.scanId);
    expect(full?.ingredients, ['Oats', 'Milk']);
  });

  test('bulk local history delete stays scoped to the active profile', () async {
    const firstUid = 'local-0123456789abcdef0123456789abcdef';
    const secondUid = 'local-fedcba9876543210fedcba9876543210';
    Future<void> addFor(String uid, String id) async {
      await FoodRepository.instance.setAccount(FoodAccount(uid: uid,
          isGuest: true, state: AccountState.guest));
      final scan = FoodScanResult(scanId: id, productName: 'Observed label',
          storageOrigin: 'device', analysisEngine: 'local', scannedAt: DateTime.utc(2026, 12, 14));
      expect(await FoodRepository.instance.commitLocalScan(scan,
          expectedUid: uid, expectedGeneration: FoodRepository.instance.accountGeneration), isTrue);
    }
    await addFor(firstUid, 'a' * 64);
    await addFor(secondUid, 'b' * 64);
    final beforeDelete = await SharedPreferences.getInstance();
    await beforeDelete.setString('food_scan_item_${secondUid}_${'c' * 64}', 'orphan');
    await beforeDelete.setString('food_ann_${secondUid}_${'c' * 64}', 'orphan');
    await FoodRepository.instance.clearLocalProfileHistory(expectedUid: secondUid,
        expectedGeneration: FoodRepository.instance.accountGeneration);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('food_scan_item_${firstUid}_${'a' * 64}'), isNotNull);
    expect(prefs.getString('food_scan_item_${secondUid}_${'b' * 64}'), isNull);
    expect(prefs.getString('food_scan_item_${secondUid}_${'c' * 64}'), isNull);
    expect(prefs.getString('food_ann_${secondUid}_${'c' * 64}'), isNull);
    expect(FoodRepository.instance.scans, isEmpty);
  });

  test('server history clear keeps local Hybrid evidence and detaches remote ID', () async {
    const uid = 'member-history-owner';
    await FoodRepository.instance.setAccount(const FoodAccount(uid: uid,
        isGuest: false, state: AccountState.signedIn));
    final generation = FoodRepository.instance.accountGeneration;
    final at = DateTime.utc(2026, 12, 14);
    final hybrid = FoodScanResult(scanId: 'c' * 64, productName: 'Observed label',
        storageOrigin: 'device', analysisEngine: 'hybrid', remoteScanId: 'd' * 64,
        scannedAt: at, labelDetails: const {'ocrLines': [{'text': 'Milk'}]});
    expect(await FoodRepository.instance.commitLocalScan(hybrid,
        expectedUid: uid, expectedGeneration: generation), isTrue);
    FoodRepository.instance.commitCompletedScan(FoodScanResult(scanId: 'e' * 64,
        productName: 'Remote label', scannedAt: at),
        expectedUid: uid, expectedGeneration: generation);
    await FoodRepository.instance.clearServerHistoryLocal(totalScans: 0, historyEpoch: 1);
    final scans = FoodRepository.instance.scans;
    expect(scans, hasLength(1));
    expect(scans.single.scanId, hybrid.scanId);
    expect(scans.single.remoteScanId, isNull);
    expect(scans.single.labelDetails?['ocrLines'], isNotEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('food_scan_item_${uid}_${hybrid.scanId}'),
        isNot(contains('remoteScanId')));
  });
}

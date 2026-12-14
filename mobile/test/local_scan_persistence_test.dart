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
}

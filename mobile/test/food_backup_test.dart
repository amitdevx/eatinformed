import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_backup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('food backup roundtrip preserves preferences without restoring identity', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = FoodRepository.instance;
    await repository.setAccount(const FoodAccount(uid: 'backup-owner', isGuest: true));
    repository.setAllergies(
      FoodAllergies.fromJson({
        'items': ['Milk'],
      }),
    );
    repository.addScan(
      FoodScanResult(scanId: 'a' * 64, productName: 'Test label', scannedAt: DateTime(2026, 11, 30)),
    );
    final backup = exportFoodBackup(repository);
    expect(backup.containsKey('token'), isFalse);
    expect(backup.containsKey('account'), isFalse);
    await restoreFoodBackup(backup, repository);
    expect(repository.account.uid, 'backup-owner');
    expect(repository.allergies.items, ['Milk']);
    expect(repository.scans.length, 1);
    await repository.setAccount(const FoodAccount(uid: 'different-owner', isGuest: true));
    await expectLater(restoreFoodBackup(backup, repository), throwsFormatException);
    expect(repository.scans, isEmpty);
  });
}

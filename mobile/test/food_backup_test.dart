import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_backup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('invalid milestone metadata rejects the whole backup before editing preferences', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'validation-owner', isGuest: true));
    repo.setAllergies(const FoodAllergies(items: ['Milk']));
    for (final milestone in [
      {'id': 'invented_award', 'earnedAt': '2026-01-01T00:00:00Z'},
      {'id': 'welcome', 'earnedAt': 'not-a-date'},
      {'id': 'welcome', 'earnedAt': '2999-01-01T00:00:00Z'},
    ]) {
      final backup = {
        'version': 2,
        'ownerUid': repo.account.uid,
        'scans': <dynamic>[],
        'allergies': {'items': ['Soy']},
        'milestones': [milestone],
      };
      await expectLater(restoreFoodBackup(backup, repo), throwsFormatException);
      expect(repo.allergies.items, ['Milk']);
      expect(repo.getMilestones().every((m) => !m.isEarned), isTrue);
    }
  });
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

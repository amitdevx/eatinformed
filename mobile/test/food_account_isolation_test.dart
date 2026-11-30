import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_account_media.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:typed_data';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('local scans and allergies stay with their account UID', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = FoodFixtureRepository.instance;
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
    await FoodAccountMedia.switchTo('media-bob');
    expect(fit.profilePhoto, isNull);
    expect(fit.profileBanner, isNull);
    await FoodAccountMedia.switchTo('media-alice');
    expect(fit.profilePhoto, [1, 2, 3]);
    expect(fit.profileBanner, [4, 5, 6]);
  });
}

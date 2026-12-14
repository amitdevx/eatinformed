import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/analysis_capabilities.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await FoodRepository.instance.setAccount(FoodAccount.signedOut);
  });

  test('explicit local profile is stable and never reads another owner preference', () async {
    final local = await FoodAuthService.instance.startLocalOnlyProfile();
    expect(local.isLocalOnly, isTrue);
    expect(local.uid, matches(RegExp(r'^local-[a-f0-9]{32}$')));
    expect(await AnalysisPreference.instance.read(), AnalysisEngine.local);
    final restored = await FoodAuthService.instance.restoreStartupAccount();
    expect(restored.account?.uid, local.uid);
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'remote-member', isGuest: false,
        state: AccountState.signedIn));
    expect(await AnalysisPreference.instance.read(), AnalysisEngine.cloud);
    await FoodRepository.instance.setAccount(local);
    expect(await AnalysisPreference.instance.read(), AnalysisEngine.local);
    await expectLater(AnalysisPreference.instance.set(AnalysisEngine.hybrid), throwsStateError);
  });
}

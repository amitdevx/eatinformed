import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/services/analysis_capabilities.dart';
import 'package:eatinformed/models/food_contracts.dart';

void main() {
  test('Local never admits cloud analysis even with a valid session and quota', () {
    const local = AnalysisCapabilities(
      engine: AnalysisEngine.local,
      catalogReady: false,
      ocrSupported: true,
      connected: true,
      sessionVerified: true,
      quotaAvailable: true,
    );
    expect(local.canAnalyzeInCloud, isFalse);
    expect(local.canAnalyzeLocally, isTrue);
    expect(local.needsCatalogSetup, isTrue);
  });

  test('Hybrid can offer enhancement only with verified quota and connection', () {
    const hybrid = AnalysisCapabilities(
      engine: AnalysisEngine.hybrid,
      catalogReady: true,
      ocrSupported: true,
      connected: true,
      sessionVerified: true,
      quotaAvailable: false,
    );
    expect(hybrid.canAnalyzeLocally, isTrue);
    expect(hybrid.canOfferHybridEnhancement, isFalse);
  });

  test('resolver requires a cloud-capable owner and verified quota', () {
    const localAccount = FoodAccount(uid: 'local-0123456789abcdef0123456789abcdef',
        isGuest: true, state: AccountState.guest);
    const member = FoodAccount(uid: 'member', isGuest: false,
        state: AccountState.signedIn);
    final blocked = AnalysisCapabilities.resolve(engine: AnalysisEngine.hybrid,
        account: localAccount, catalogReady: false, ocrSupported: true,
        cloudStatusVerified: true, quotaAvailable: true);
    expect(blocked.canOfferHybridEnhancement, isFalse);
    expect(blocked.canAnalyzeLocally, isTrue);
    final verified = AnalysisCapabilities.resolve(engine: AnalysisEngine.hybrid,
        account: member, catalogReady: true, ocrSupported: true,
        cloudStatusVerified: true, quotaAvailable: true);
    expect(verified.canOfferHybridEnhancement, isTrue);
    expect(AnalysisCapabilities.resolve(engine: AnalysisEngine.local,
        account: member, catalogReady: false, ocrSupported: true,
        cloudStatusVerified: true, quotaAvailable: true).canAnalyzeInCloud, isFalse);
  });
}

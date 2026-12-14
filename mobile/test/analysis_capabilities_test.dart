import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/services/analysis_capabilities.dart';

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
    expect(local.canAnalyzeLocally, isFalse);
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
}

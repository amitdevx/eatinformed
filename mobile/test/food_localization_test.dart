import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/l10n/l10n.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';

void main() {
  testWidgets('changing language updates active onboarding food titles', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.setLanguage('en');
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cloud'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In & Sync'), findsOneWidget);
    fit.setLanguage('es');
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión y sincronizar'), findsOneWidget);
    expect(find.text('Sign In & Sync'), findsNothing);
    fit.setLanguage('en');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
  });

  test('all offered locales have food-specific navigation translations', () {
    for (final code in appLanguages.where((code) => code != 'en')) {
      final strings = lookupAppLocalizations(localeOf(code));
      expect(strings.foodScanHistory, isNot('Scan History'), reason: code);
      expect(strings.foodSignInSync, isNot('Sign In & Sync'), reason: code);
      expect(strings.foodCloseScannerSemantics, isNot('Close scanner'), reason: code);
      expect(strings.foodAnalyzeLabel, isNot('Analyze label'), reason: code);
      expect(strings.foodQuotaRemaining(2, 4), contains('2'), reason: code);
      expect(strings.foodQuotaRemaining(2, 4), contains('4'), reason: code);
      expect(strings.foodDeclaredAllergensTitle, isNot('Declared allergens & cross-contact'), reason: code);
      expect(strings.foodNutritionFactsTitle, isNot('Nutrition Facts'), reason: code);
      expect(strings.foodPassportStatusGuest, isNot('Guest passport · Saved on this device'), reason: code);
      expect(strings.foodScanningMilestonesSubtitle, isNot('Food scanning milestones'), reason: code);
    }
  });
}

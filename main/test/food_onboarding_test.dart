import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/app/gymmane_app.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/onboarding_screen.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';

void main() {
  testWidgets('onboarding has no fitness setup or place creation', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    final places = fit.places.length;

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsOneWidget);
    final pages = tester.widget<PageView>(find.byType(PageView));
    expect((pages.childrenDelegate as SliverChildListDelegate).children.length, 5);
    expect(fit.places.length, places);

    // Verify Welcome step on page 0
    expect(find.text('EatInformed'), findsOneWidget);

    // Tap Next to navigate to Account step
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In & Sync'), findsOneWidget);

    // Verify no gym equipment, weight or training goal text in onboarding
    expect(find.textContaining('barbell'), findsNothing);
    expect(find.textContaining('Bench Press'), findsNothing);
    expect(find.textContaining('Gym Equipment'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('completing onboarding marks onboarded without gym data creation', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;

    final initialPlaces = fit.places.length;
    final initialRoutines = fit.routines.length;

    fit.completeOnboarding();
    expect(fit.onboarded, isTrue);
    expect(fit.places.length, initialPlaces);
    expect(fit.routines.length, initialRoutines);
  });

  testWidgets('allergy editor deduplicates, trims and bounds items to 20', (tester) async {
    final raw = ['  Milk ', 'PEANUTS', 'milk', 'Soy'];
    final normalized = FoodAllergies.normalize(raw);
    expect(normalized, ['Milk', 'PEANUTS', 'Soy']);
    expect(normalized.length, 3);

    final capped = FoodAllergies.normalize([
      for (int i = 0; i < 25; i++) 'Allergen_$i',
    ]);
    expect(capped.length, 20);
  });
}

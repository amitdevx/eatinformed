import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/app/gymmane_app.dart';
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
    expect((pages.childrenDelegate as SliverChildListDelegate).children.length, 3);
    expect(fit.places.length, places);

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
}

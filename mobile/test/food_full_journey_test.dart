import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/app/gymmane_app.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/food_result_screen.dart';
import 'package:eatinformed/screens/home_screen.dart';
import 'package:eatinformed/screens/onboarding_screen.dart';
import 'package:eatinformed/screens/profile_screen.dart';
import 'package:eatinformed/screens/scan_history_screen.dart';
import 'package:eatinformed/screens/scanner_sheet.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/widgets/food_medal_shelf.dart';
import 'package:eatinformed/widgets/ui_kit.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    FoodFixtureRepository.instance.reset();
    fit.lowEndAsked = true;
  });

  testWidgets('full food user journey: onboarding, home, scanner, result, history, medals', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 1. Initial Launch / Onboarding
    fit.onboarded = false;
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('EatInformed'), findsOneWidget);

    // Advance to Account step
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In & Sync'), findsOneWidget);
    expect(find.text('Continue as Guest'), findsOneWidget);

    // Tap Continue as Guest
    await tester.tap(find.text('Continue as Guest'));
    await tester.pumpAndSettle();

    // Advance to Name step
    expect(find.text('What should we call you?'), findsOneWidget);
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();

    // Advance to Allergies step
    expect(find.text('Food Allergies & Guard'), findsOneWidget);
    // Select Peanuts
    final peanutChip = find.text('Peanuts');
    if (peanutChip.evaluate().isNotEmpty) {
      await tester.tap(peanutChip);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byType(PrimaryButton).last);
    await tester.pumpAndSettle();

    // Photo step -> Finish onboarding
    await tester.tap(find.byType(PrimaryButton).last);
    await tester.pumpAndSettle();

    // Now onboarded and at Home screen
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Explore EatInformed'), findsOneWidget);

    // Open Scanner
    showScannerSheet(tester.element(find.byType(HomeScreen)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ScannerSheet), findsOneWidget);

    // Simulate analyzing sample / mock result
    FoodFixtureRepository.instance.addScan(FoodFixtureRepository.sampleCleanOats.copyWith(
      scanId: 'a' * 64,
      isFixture: false,
    ));
    Navigator.of(tester.element(find.byType(ScannerSheet))).pop();
    await tester.pumpAndSettle();

    // Navigate to Scan History
    fit.goProgress();
    await tester.pumpAndSettle();
    expect(find.byType(ScanHistoryScreen), findsOneWidget);
    expect(find.text('Organic Rolled Oats'), findsOneWidget);

    // Tap scan to view FoodResultScreen
    await tester.tap(find.text('Organic Rolled Oats'));
    await tester.pumpAndSettle();
    expect(find.byType(FoodResultScreen), findsOneWidget);
    expect(find.text('100% Whole Grain Rolled Oats'), findsOneWidget);

    // Pop back to Scan History
    Navigator.of(tester.element(find.byType(FoodResultScreen))).pop();
    await tester.pumpAndSettle();

    // Navigate to Passport / ProfileScreen
    await tester.tap(find.bySemanticsLabel('Passport').last);
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.byType(FoodMedalShelf), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

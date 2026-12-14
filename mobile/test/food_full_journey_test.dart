import 'food_test_fixtures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/food_result_screen.dart';
import 'package:eatinformed/screens/home_screen.dart';
import 'package:eatinformed/screens/onboarding_screen.dart';
import 'package:eatinformed/screens/profile_screen.dart';
import 'package:eatinformed/screens/scan_history_screen.dart';
import 'package:eatinformed/screens/scanner_sheet.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/food_scan_service.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/widgets/food_medal_shelf.dart';
import 'package:eatinformed/widgets/ui_kit.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Store.instance.init();
    FoodRepository.instance.reset();
    fit.lowEndAsked = true;
  });

  tearDown(() {
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
    FoodScanService.instance.testHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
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
    await tester.tap(find.text('Cloud'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In & Sync'), findsOneWidget);
    expect(find.text('Continue as Guest'), findsOneWidget);

    // Tap Continue as Guest
    const authChannel = MethodChannel('com.eatinformed.app/auth');
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'journey-guest-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'journey-guest', 'isAnonymous': true},
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      authChannel,
      (_) async => null,
    );
    await tester.tap(find.text('Continue as Guest'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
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

    // Photo step -> performance -> finish onboarding
    await tester.tap(find.byType(PrimaryButton).last);
    await tester.pumpAndSettle();

    expect(find.text('Make it run smooth'), findsOneWidget);
    await tester.tap(find.text('Start scanning'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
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
    FoodRepository.instance.addScan(
      FoodTestFixtures.sampleCleanOats.copyWith(scanId: 'a' * 64, isFixture: false),
    );
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'test-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'test-history-guest', 'isAnonymous': true, 'name': 'Guest'},
    };
    FoodScanService.instance.testHistoryHandler = (method, {cursor, id}) async => {
      'items': [
        {
          'id': 'a' * 64,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'data': {
            'productName': 'Organic Rolled Oats',
            'brand': 'Pure Harvest',
            'ingredients': ['100% Whole Grain Rolled Oats'],
            'warnings': <String>[],
            'rating': 4.5,
            'nutrition': {'nutrients': []},
          },
        },
      ],
      'nextCursor': null,
    };
    Navigator.of(tester.element(find.byType(ScannerSheet))).pop();
    await tester.pumpAndSettle();

    // Navigate to Scan History
    fit.goScanHistory();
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
    await tester.tap(find.bySemanticsLabel('Food Passport').last);
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.byType(FoodMedalShelf), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      authChannel,
      null,
    );
    FoodAuthService.instance.testHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
  });
}

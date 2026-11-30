import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:eatinformed/app/gymmane_app.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/screens/onboarding_screen.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';

void main() {
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    FoodAuthService.instance.testChallengeHandler = (_) async => 'n' * 64;
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'test-guest-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'onboarding-guest', 'isAnonymous': true, 'name': 'Guest'},
    };
  });
  tearDown(() {
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testChallengeHandler = null;
  });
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
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue as Guest'), findsOneWidget);

    // Verify initial account state is unchanged
    expect(FoodFixtureRepository.instance.account.state, AccountState.guest);

    // Verify no gym equipment, weight or training goal text in onboarding
    expect(find.textContaining('barbell'), findsNothing);
    expect(find.textContaining('Bench Press'), findsNothing);
    expect(find.textContaining('Gym Equipment'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('authentication failure never automatically creates a guest account or advances', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    FoodFixtureRepository.instance.reset();

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    // Advance to Step 1: Sign In & Sync
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In & Sync'), findsOneWidget);

    // Mock platform channel to throw an error on Google sign-in
    const channel = MethodChannel('com.eatinformed.app/auth');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      throw PlatformException(code: 'auth_failed', message: 'Simulated sign-in error');
    });

    // Tap Continue with Google
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    // Must remain on Sign In & Sync screen
    expect(find.text('Sign In & Sync'), findsOneWidget);
    // Must NOT have advanced to name step
    expect(find.text('Choose a name for your local Food Passport. You can change it later.'), findsNothing);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('backend failure after native Google auth succeeds stays on sign-in step with error', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    FoodFixtureRepository.instance.reset();

    // Mock native channel to succeed returning Google credentials
    const channel = MethodChannel('com.eatinformed.app/auth');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      return {
        'idToken': 'mock-google-id-token',
        'id': 'test@gmail.com',
        'displayName': 'Test User',
        'givenName': 'Test',
        'familyName': 'User',
      };
    });

    // Mock FoodAuthService to reject backend exchange
    FoodAuthService.instance.testHandler = (body, {guestToken}) async {
      if (body['type'] == 'guest') {
        return {
          'status': 'success',
          'token': 'test-guest-token',
          'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
          'user': {'uid': 'onboarding-guest', 'isAnonymous': true, 'name': 'Guest'},
        };
      }
      return {'status': 'error', 'code': 'invalid_credentials', 'message': 'Token rejected by server'};
    };

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    // Advance to Step 1: Sign In & Sync
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In & Sync'), findsOneWidget);

    // Tap Continue with Google
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    // Must remain on Sign In & Sync screen
    expect(find.text('Sign In & Sync'), findsOneWidget);
    // Must NOT have advanced to name step
    expect(find.text('Choose a name for your local Food Passport. You can change it later.'), findsNothing);
    // Account state must remain guest
    expect(FoodFixtureRepository.instance.account.isGuest, isTrue);

    FoodAuthService.instance.testHandler = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('onboarding navigation is locked while Google authentication is pending', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    FoodFixtureRepository.instance.reset();

    final pending = Completer<Map<String, dynamic>>();
    const channel = MethodChannel('com.eatinformed.app/auth');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) => pending.future,
    );

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();

    await tester.tap(find.text('NEXT'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.drag(find.byType(PageView), const Offset(-350, 0));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Sign In & Sync'), findsOneWidget);
    expect(find.text('Choose a name for your local Food Passport. You can change it later.'), findsNothing);

    pending.completeError(PlatformException(code: 'test_cancelled'));
    await tester.pumpAndSettle();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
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

    final capped = FoodAllergies.normalize([for (int i = 0; i < 25; i++) 'Allergen_$i']);
    expect(capped.length, 20);
  });
}

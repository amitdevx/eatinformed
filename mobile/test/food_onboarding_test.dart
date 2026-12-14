import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/native_google_auth.dart';
import 'package:eatinformed/screens/onboarding_screen.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';

Future<void> chooseCloudAccountStep(WidgetTester tester) async {
  await tester.tap(find.text('NEXT'));
  await tester.pumpAndSettle();
  expect(find.text('Choose how to analyze'), findsOneWidget);
  await tester.tap(find.text('Cloud'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('NEXT'));
  await tester.pumpAndSettle();
  expect(find.text('Sign In & Sync'), findsOneWidget);
}

void main() {
  setUp(() async {
    NativeGoogleAuth.instance.testHandler = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.path,
    );
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    await FoodRepository.instance.setAccount(FoodAccount.defaultGuest);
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
    NativeGoogleAuth.instance.testHandler = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
  });
  testWidgets('returning guest keeps its UID and allergies when resuming onboarding', (tester) async {
    tester.view.physicalSize = const Size(393, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    final repo = FoodRepository.instance;
    await repo.setAccount(const FoodAccount(uid: 'returning-guest', isGuest: true));
    repo.setAllergies(const FoodAllergies(items: ['Milk']));
    await repo.persistLocalSnapshot();
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    await chooseCloudAccountStep(tester);
    await tester.ensureVisible(find.text('Continue as Guest'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Guest'));
    await tester.pumpAndSettle();
    expect(find.text('What should we call you?'), findsOneWidget);
    expect(repo.account.uid, 'returning-guest');
    expect(repo.allergies.items, ['Milk']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('fast onboarding swipes, Next and Skip cannot bypass account choice', (tester) async {
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    await FoodRepository.instance.setAccount(FoodAccount.signedOut);
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    final pages = find.byType(PageView);
    await tester.fling(pages, const Offset(-650, 0), 3500);
    await tester.pumpAndSettle();
    expect(find.text('Choose how to analyze'), findsOneWidget);
    // A swipe can reach mode choice, but the account page is constructed only
    // after an explicit engine choice.
    expect(find.text('Sign In & Sync'), findsNothing);
    await tester.fling(pages, const Offset(-650, 0), 3500);
    await tester.pumpAndSettle();
    expect(find.text('Choose how to analyze'), findsOneWidget);
    await tester.tap(find.text('Cloud'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In & Sync'), findsOneWidget);

    await tester.fling(pages, const Offset(-650, 0), 3500);
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEXT'));
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In & Sync'), findsOneWidget);
    expect(fit.onboarded, isFalse);
    expect(FoodRepository.instance.account.isSignedOut, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a returning device requires setup after choosing a fresh local guest', (tester) async {
    tester.view.physicalSize = const Size(393, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await Store.instance.init();
    fit.onboarded = true;
    fit.lowEndAsked = true;
    final repo = FoodRepository.instance;
    await repo.setAccount(FoodAccount.signedOut);
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue as Guest'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Guest'));
    await tester.pumpAndSettle();

    expect(find.text('What should we call you?'), findsOneWidget);
    expect(repo.isCurrentAccountOnboarded, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('food_local_guest_active'), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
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
    expect((pages.childrenDelegate as SliverChildListDelegate).children.length, 2);
    expect(fit.places.length, places);

    // Verify Welcome step on page 0
    expect(find.text('EatInformed'), findsOneWidget);

    // Tap Next to navigate to Account step
    await chooseCloudAccountStep(tester);
    final chosenPages = tester.widget<PageView>(find.byType(PageView));
    expect((chosenPages.childrenDelegate as SliverChildListDelegate).children.length, 3);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue as Guest'), findsOneWidget);

    // Verify initial account state is unchanged
    expect(FoodRepository.instance.account.state, AccountState.guest);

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
    FoodRepository.instance.reset();

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    // Advance to Step 1: Sign In & Sync
    await chooseCloudAccountStep(tester);

    NativeGoogleAuth.instance.testHandler = ({serverClientId, nonce, forcePicker = false}) async {
      throw const NativeGoogleAuthException('auth_failed', 'Simulated sign-in error');
    };

    // Tap Continue with Google
    await tester.tap(find.text('Continue with Google'));
    // Allow the injected native auth failure and its error message to render.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Must remain on Sign In & Sync screen
    expect(find.text('Sign In & Sync'), findsOneWidget);
    // Must NOT have advanced to name step
    expect(find.text('Choose a name for your local Food Passport. You can change it later.'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('backend failure after native Google auth succeeds stays on sign-in step with error', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    FoodRepository.instance.reset();

    // Mock native channel to succeed returning Google credentials
    NativeGoogleAuth.instance.testHandler = ({serverClientId, nonce, forcePicker = false}) async =>
        const GoogleAuthResult(idToken: 'mock-google-id-token', email: 'test@gmail.com', displayName: 'Test User');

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
    await chooseCloudAccountStep(tester);

    // Tap Continue with Google
    await tester.tap(find.text('Continue with Google'));
    // Let the injected native auth and backend failure render their error state.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Must remain on Sign In & Sync screen
    expect(find.text('Sign In & Sync'), findsOneWidget);
    // Must NOT have advanced to name step
    expect(find.text('Choose a name for your local Food Passport. You can change it later.'), findsNothing);
    // Account state must remain guest
    expect(FoodRepository.instance.account.isGuest, isTrue);

    FoodAuthService.instance.testHandler = null;
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('onboarding navigation is locked while Google authentication is pending', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    FoodRepository.instance.reset();

    final pending = Completer<GoogleAuthResult?>();
    NativeGoogleAuth.instance.testHandler = ({serverClientId, nonce, forcePicker = false}) => pending.future;

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    await chooseCloudAccountStep(tester);
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();

    await tester.tap(find.text('NEXT'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.drag(find.byType(PageView), const Offset(-350, 0));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Sign In & Sync'), findsOneWidget);
    expect(find.text('Choose a name for your local Food Passport. You can change it later.'), findsNothing);

    pending.complete(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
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

  testWidgets('disposing onboarding during pending Google exchange causes no controller errors', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = false;
    fit.lowEndAsked = true;
    FoodRepository.instance.reset();

    final pending = Completer<GoogleAuthResult?>();
    NativeGoogleAuth.instance.testHandler = ({serverClientId, nonce, forcePicker = false}) => pending.future;

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    await chooseCloudAccountStep(tester);
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();

    // Dispose OnboardingScreen while Google sign-in is still in-flight.
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(
      const GoogleAuthResult(idToken: 'late-token', email: 'late@example.test', displayName: 'Late'),
    );
    await tester.pump();
  });

  testWidgets('R3-030: new signed-in member on onboarded device gets preference setup while returning member skips it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.onboarded = true;
    fit.lowEndAsked = true;
    final repo = FoodRepository.instance;

    // Fresh member with no account-level onboarding sees preference setup step (step 2).
    await repo.setAccount(const FoodAccount(uid: 'new-member-uid', isGuest: false, state: AccountState.signedIn));
    expect(repo.isCurrentAccountOnboarded, isFalse);

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('What should we call you?'), findsOneWidget);

    // Returning member with account-level onboarding goes directly to Home.
    await repo.markAccountOnboarded();
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

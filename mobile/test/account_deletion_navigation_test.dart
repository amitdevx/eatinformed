import 'dart:convert';
import 'dart:io';
import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/onboarding_screen.dart';
import 'package:eatinformed/screens/profile_screen.dart';
import 'package:eatinformed/screens/settings_screen.dart';
import 'package:eatinformed/services/food_account_media.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/app_settings.dart';
import 'package:eatinformed/state/moments_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    const docsChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      docsChannel,
      (_) async => Directory.systemTemp.path,
    );
    const authChannel = MethodChannel('com.eatinformed.app/auth');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      authChannel,
      (_) async => null,
    );
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Store.instance.init();
    await FoodRepository.instance.reset();
    FoodAccountMedia.resetInMemoryStateForTest();
    momentsStore.resetForTest();
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
    appSettings.resetRoute('home');
    appSettings.setThemePref('system');
    appSettings.setCalmMotion(false);
    appSettings.onboarded = true;
    appSettings.lowEndAsked = true;
  });

  tearDown(() {
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testProfileHandler = null;
  });

  testWidgets('Interrupted account deletion resumes from sign-in without reopening private routes', (
    tester,
  ) async {
    const uid = 'member-deleted-from-settings';
    appSettings.setThemePref('amoled');
    appSettings.setCalmMotion(true);
    await FoodRepository.instance.setAccount(
      const FoodAccount(uid: uid, isGuest: false, state: AccountState.signedIn),
    );
    await FoodRepository.instance.markAccountOnboarded();
    final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
    await FlutterSecureStorage().write(
      key: 'auth_session',
      value: jsonEncode({'v': 1, 'token': 'token', 'expiresAt': expiry, 'uid': uid, 'isGuest': false}),
    );
    var deletions = 0;
    String? receipt;
    FoodAuthService.instance.testProfileHandler = (method, token, body) async {
      if (method == 'DELETE') {
        deletions++;
        if (deletions == 1) {
          expect(token, 'token');
          receipt = body?['key'] as String;
          throw const MobileAuthHttpException(
            503,
            'Deletion cleanup was interrupted.',
            code: 'deletion_incomplete',
            uid: uid,
          );
        }
        expect(token, isEmpty);
        expect(body?['uid'], uid);
        expect(body?['receipt'], receipt);
        return {'status': 'success', 'uid': uid};
      }
      return {'status': 'success'};
    };
    appSettings.goPassport();
    appSettings.goPreferences();
    appSettings.pushRoute('preferences/data');

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    final delete = find.text('Delete Account');
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete Permanently'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(deletions, 0);
    expect(FoodRepository.instance.account.uid, uid);
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete Permanently'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, Delete My Account'));
    await tester.pumpAndSettle();

    final onboarding = find.byType(OnboardingScreen);
    expect(tester.widget<OnboardingScreen>(onboarding).initialStep, 1);
    expect(FoodRepository.instance.account.isSignedOut, isTrue);
    expect(deletions, 1);
    expect(await FoodAuthService.instance.getSessionToken(), isNull);
    final resume = find.text('Resume account deletion');
    await tester.ensureVisible(resume);
    await tester.tap(resume);
    await tester.pumpAndSettle();

    // Let the real profile-media filesystem operations complete between widget frames.
    final auth = FoodAuthService.instance;
    for (var frame = 0; frame < 100 && await auth.getPendingDeletionReceipt() != null; frame++) {
      await tester.runAsync(() => FileSystemEntity.type(Directory.systemTemp.path));
      await tester.pump();
    }
    expect(await auth.getPendingDeletionReceipt(), isNull);
    await tester.pumpAndSettle();

    expect(deletions, 2);
    expect(resume, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(onboarding, findsOneWidget);
    expect(find.byType(ProfileScreen), findsNothing);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(appSettings.themePref, 'amoled');
    expect(appSettings.calmMotion, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/screens/about_screen.dart';
import 'package:eatinformed/screens/additives_screen.dart';
import 'package:eatinformed/screens/home_screen.dart';
import 'package:eatinformed/screens/profile_screen.dart';
import 'package:eatinformed/screens/scan_history_screen.dart';
import 'package:eatinformed/screens/scanner_sheet.dart';
import 'package:eatinformed/screens/settings_screen.dart';
import 'package:eatinformed/l10n/app_localizations.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/food_scan_service.dart';
import 'package:eatinformed/services/server/server_link.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/theme/app_theme.dart';
import 'package:eatinformed/widgets/award_celebration.dart';
import 'package:eatinformed/widgets/home_folder.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Store.instance.init();
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'navigation-guest-token',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'navigation-guest', 'isAnonymous': true},
    };
    FoodScanService.instance.testHistoryHandler = (method, {cursor, id}) async => {
      'items': <Map<String, dynamic>>[],
      'nextCursor': null,
    };
    fit.onboarded = true;
    fit.lowEndAsked = true;
    fit.route = 'home';
    rootBundle.evict('assets/data/additives.json');
  });

  tearDown(() {
    FoodAuthService.instance.testHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
  });

  testWidgets('Home scan badge reflects completed scans instead of a fixed fitness stat', (tester) async {
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'home-scan-count', isGuest: true));
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == '0 saved food scans',
      ),
      findsOneWidget,
    );

    FoodRepository.instance.addScan(
      FoodScanResult(
        scanId: 'a' * 64,
        productName: 'Test label',
        ingredients: const ['Oats'],
        scannedAt: DateTime.now(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == '1 saved food scans',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Home hero logo clears its copy and folder icons at phone widths', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in [320.0, 390.0, 430.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpWidget(const EatInformedApp());
      await tester.pumpAndSettle();

      final logo = find.byWidgetPredicate((widget) =>
          widget is Image && widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == 'assets/img/eatinformed_logo.png');
      final subtitle = find.textContaining('Scan food packages');
      expect(logo, findsOneWidget);
      expect(subtitle, findsOneWidget);
      expect(tester.getBottomRight(logo).dy, lessThan(tester.getTopLeft(subtitle).dy), reason: '$width px');

      final firstFolder = find.byType(HomeFolder).first;
      final peek = find.descendant(
        of: firstFolder,
        matching: find.byIcon(PhosphorIconsRegular.clockCounterClockwise),
      );
      expect(peek, findsOneWidget);
      expect(tester.getBottomRight(peek).dy, lessThan(tester.getTopLeft(firstFolder).dy + 60), reason: '$width px');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('food destinations stay mapped at narrow phone width', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    expect(find.textContaining('88%'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Scan History').last);
    await tester.pumpAndSettle();
    expect(find.byType(ScanHistoryScreen), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Additives').last);
    await tester.pumpAndSettle();
    expect(find.byType(AdditivesScreen), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Food Passport').last);
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.text('Flags Avoided'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cancelling a horizontal or long-press tab drag clears the preview', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    final home = find.byIcon(PhosphorIconsFill.house).last;
    final history = find.bySemanticsLabel('Scan History').last;
    final start = tester.getCenter(home);
    final target = tester.getCenter(history);
    for (final longPress in [false, true]) {
      final gesture = await tester.startGesture(start);
      if (longPress) {
        await tester.pump(const Duration(milliseconds: 600));
      } else {
        await gesture.moveBy(const Offset(24, 0));
      }
      await gesture.moveTo(target);
      await tester.pump();
      expect(fit.route, 'home');
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(fit.route, 'home');
    }

    final completed = await tester.startGesture(start);
    await completed.moveBy(const Offset(24, 0));
    await completed.moveTo(target);
    await completed.up();
    await tester.pumpAndSettle();
    expect(fit.route, 'history');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('main content swipes skip Scanner and respect search focus and child routes', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    Future<void> swipeLeft() async {
      await tester.dragFrom(const Offset(310, 340), const Offset(-220, 0));
      await tester.pumpAndSettle();
    }

    await swipeLeft();
    expect(fit.route, 'history');
    await swipeLeft();
    expect(fit.route, 'additives');

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await swipeLeft();
    expect(fit.route, 'additives');

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await swipeLeft();
    expect(fit.route, 'passport');
    expect(find.byType(ScannerSheet), findsNothing);

    fit.goAbout();
    await tester.pumpAndSettle();
    await swipeLeft();
    expect(find.byType(AboutScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('legacy workout awards never overlay the food app', (tester) async {
    fit.pendingAwards.clear();
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    fit.pendingAwards.add(AwardId.workouts10);
    fit.setThemePref('light');
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(AwardCelebration), findsNothing);
    fit.pendingAwards.clear();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('center scan FAB opens truthful scanner sheet', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    final scanIcons = find.byIcon(PhosphorIconsBold.scan);
    expect(scanIcons, findsWidgets);

    // Tap the scan icon in the bottom bar
    await tester.tap(scanIcons.last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ScannerSheet), findsOneWidget);
    expect(
      find.descendant(of: find.byType(ScannerSheet), matching: find.text('Scan food label')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('settings and about routes pin to tab 3 and return cleanly', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    // Navigate to preferences directly
    fit.goPreferences();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    // Verify preferences subcategories also render SettingsScreen
    fit.route = 'preferences/training';
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    fit.route = 'preferences/data';
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    // Navigate to about
    fit.goAbout();
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsOneWidget);

    // Return to home
    fit.goHome();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Account category is visible and labels the guest reset accurately', (tester) async {
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'settings-guest', isGuest: true));
    fit.goPreferences();
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    expect(find.text('Account & Identity'), findsOneWidget);
    await tester.tap(find.text('Account & Identity'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In with Google'), findsOneWidget);
    expect(find.text('Reset Guest Profile'), findsOneWidget);
    expect(find.text('Sign Out'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('obsolete fitness routes fallback gracefully without crashing or starting workouts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    // Verify obsolete 'train' route renders HomeScreen without session
    fit.route = 'train';
    await tester.pumpAndSettle();
    expect(fit.isSessionActive, isFalse);
    expect(find.byType(HomeScreen), findsOneWidget);

    // Verify obsolete 'session' route renders HomeScreen without starting timers
    fit.route = 'session';
    await tester.pumpAndSettle();
    expect(fit.isSessionActive, isFalse);
    expect(find.byType(HomeScreen), findsOneWidget);

    // Verify obsolete 'places' route falls back safely to HomeScreen
    fit.route = 'places';
    await tester.pumpAndSettle();
    expect(fit.isSessionActive, isFalse);
    expect(find.byType(HomeScreen), findsOneWidget);

    // Verify obsolete 'measures' route falls back safely to HomeScreen
    fit.route = 'measures';
    await tester.pumpAndSettle();
    expect(fit.isSessionActive, isFalse);
    expect(find.byType(HomeScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('canonical food routes, additive search, RTL + 2x text scale, and web boundary work cleanly', (
    tester,
  ) async {
    expect(ServerLink.webSyncEnabled, isFalse);
    await ServerLink.instance.connect();
    expect(ServerLink.instance.available, isFalse);

    expect(await Store.instance.save({'broken': double.nan}), isTrue);

    fit.goScanHistory();
    expect(fit.route, 'history');
    fit.goAdditives();
    expect(fit.route, 'additives');

    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2.0)),
          child: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: AdditivesScreen())),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.byType(TextField),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), '---');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('No matching additives.'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No matching additives.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'كربون');
    await tester.pumpAndSettle();
    expect(find.text('No matching additives.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'E407');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('Carrageenan'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Carrageenan'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

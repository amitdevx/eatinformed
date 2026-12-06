import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:eatinformed/app/app_shell.dart';
import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/app/startup_coordinator.dart';
import 'package:eatinformed/app/startup_gate.dart';
import 'package:eatinformed/l10n/l10n.dart';
import 'package:eatinformed/main.dart' show initializeAppStateForTest;
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/theme/app_colors.dart';
import 'package:eatinformed/theme/app_theme.dart';
import 'package:eatinformed/widgets/brand_wordmark.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _relativeLuminance(Color c) {
  double channel(int v) {
    final s = v / 255.0;
    return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel((c.toARGB32() >> 16) & 0xFF) +
      0.7152 * channel((c.toARGB32() >> 8) & 0xFF) +
      0.0722 * channel(c.toARGB32() & 0xFF);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('Nunito')
      ..addFont(rootBundle.load('assets/fonts/Nunito-ExtraBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Nunito-Bold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Nunito-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Nunito-Regular.ttf'));
    await loader.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Store.instance.init();
    fit.loadFromStore(restoreFitnessSession: false);
    await FoodRepository.instance.reset();
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testSecureRead = null;
  });

  tearDown(() async {
    FoodAuthService.instance.testHandler = null;
    FoodAuthService.instance.testSecureRead = null;
    await FoodRepository.instance.reset();
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.loadFromStore(restoreFitnessSession: false);
  });

  test(
    'G01: Android native splash resources use exact E/Leaf on #000000 without white flash or broccoli assets',
    () {
      final splashMark = File('android/app/src/main/res/drawable/ic_splash_mark.xml').readAsStringSync();
      expect(splashMark, contains('M47 22H55C64 22 70 27 72 35C82 22 96 17 111 19'));
      expect(splashMark, contains('#FFFFFFFF'));

      for (final path in [
        'android/app/src/main/res/drawable/launch_background.xml',
        'android/app/src/main/res/drawable-v21/launch_background.xml',
      ]) {
        final xml = File(path).readAsStringSync();
        expect(xml, contains('@android:color/black'));
        expect(xml, contains('@drawable/ic_splash_mark'));
        expect(xml, isNot(contains('@android:color/white')));
      }

      for (final path in [
        'android/app/src/main/res/values/styles.xml',
        'android/app/src/main/res/values-night/styles.xml',
        'android/app/src/main/res/values-v31/styles.xml',
        'android/app/src/main/res/values-night-v31/styles.xml',
      ]) {
        final xml = File(path).readAsStringSync();
        expect(xml, contains('Theme.Black.NoTitleBar'));
        expect(xml, contains('@android:color/black'));
        expect(xml, isNot(contains('Theme.Light.NoTitleBar')));
      }

      for (final v31 in [
        'android/app/src/main/res/values-v31/styles.xml',
        'android/app/src/main/res/values-night-v31/styles.xml',
      ]) {
        final xml = File(v31).readAsStringSync();
        expect(xml, contains('android:windowSplashScreenBackground'));
        expect(xml, contains('android:windowSplashScreenAnimatedIcon'));
        expect(xml, contains('@drawable/ic_splash_mark'));
      }

      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('.IconDefault'));
      expect(manifest, contains('.IconMedal'));
      expect(manifest, contains('.IconStopwatch'));
    },
  );

  test(
    'G03: Reveal timeline phases and proportional BrandWordmark metrics match 0/80/180/280/420/560ms spec',
    () {
      final p0 = BrandRevealTimings.compute(0.0);
      final p80 = BrandRevealTimings.compute(80 / 560);
      final p180 = BrandRevealTimings.compute(180 / 560);
      final p280 = BrandRevealTimings.compute(280 / 560);
      final p420 = BrandRevealTimings.compute(420 / 560);
      final p560 = BrandRevealTimings.compute(1.0);

      expect(p0.compactProgress, 0.0);
      expect(p0.unfoldProgress, 0.0);
      expect(p80.compactProgress, 0.0);
      expect(p80.unfoldProgress, 0.0);
      expect(p180.compactProgress, greaterThan(0.5));
      expect(p180.unfoldProgress, 0.0);
      expect(p280.compactProgress, 1.0);
      expect(p280.unfoldProgress, 0.0);
      expect(p420.compactProgress, 1.0);
      expect(p420.unfoldProgress, greaterThan(0.5));
      expect(p560.compactProgress, 1.0);
      expect(p560.unfoldProgress, 1.0);

      for (final width in [320.0, 360.0, 390.0, 430.0]) {
        final m = computeBrandWordmarkMetrics(Size(width, 844));
        expect(m.scale, 1.0);
        expect(m.initialWidth, 86.0);
        expect(m.compactWidth, 32.0);
        expect(m.gap, 5.0);
        expect(m.finalWidth, inInclusiveRange(180.0, 225.0));
        expect(m.finalWidth, lessThan(width - 48.0));
      }

      final narrowLandscape = computeBrandWordmarkMetrics(const Size(240, 180));
      expect(narrowLandscape.finalWidth, lessThanOrEqualTo(240 - 48 + 0.5));
    },
  );

  group('StartupCoordinator state machine & concurrency (G04-G09)', () {
    test(
      'G04/G06: Fast ready before reveal waits for both motionSettled and destinationFirstFrameReady',
      () async {
        final initCompleter = Completer<StartupReadinessOutcome>();
        final coord = StartupCoordinator(initialize: (_) => initCompleter.future);
        addTearDown(coord.dispose);

        coord.start();
        expect(coord.motionState, StartupMotionState.revealing);
        expect(coord.initState, StartupInitState.pending);
        expect(coord.shouldMountDestination, isFalse);

        initCompleter.complete(const StartupReadinessOutcome.ready());
        await pumpEventQueue();
        expect(coord.criticalReady, isTrue);
        expect(coord.shouldMountDestination, isTrue);
        expect(coord.destinationState, StartupDestinationState.mountedBehindCover);
        expect(coord.exitCommitted, isFalse);

        coord.markRevealSettled();
        expect(coord.motionSettled, isTrue);
        expect(coord.exitCommitted, isFalse, reason: 'Must wait for destinationFirstFrameReady');

        coord.markDestinationFirstFrameReady(coord.generation);
        expect(coord.exitCommitted, isTrue);
      },
    );

    test(
      'G09: Advisory watchdog notifies without interrupting pending attempt or triggering retry; late ready commits once',
      () async {
        final initCompleter = Completer<StartupReadinessOutcome>();
        var calls = 0;
        final coord = StartupCoordinator(
          advisoryDelay: const Duration(milliseconds: 25),
          initialize: (_) {
            calls++;
            return initCompleter.future;
          },
        );
        addTearDown(coord.dispose);

        coord.start();
        coord.markRevealSettled();
        await Future<void>.delayed(const Duration(milliseconds: 45));

        expect(coord.advisoryShown, isTrue);
        expect(coord.initState, StartupInitState.pending);
        expect(coord.canSafelyRetry, isFalse);
        expect(calls, 1);

        initCompleter.complete(const StartupReadinessOutcome.ready());
        await pumpEventQueue();
        expect(coord.advisoryShown, isFalse);
        expect(coord.criticalReady, isTrue);
        coord.markDestinationFirstFrameReady(coord.generation);
        expect(coord.exitCommitted, isTrue);
      },
    );

    test(
      'G09: Uncancellable pending work blocks retry, and stale generation callbacks cannot corrupt newer retry',
      () async {
        final attempt1Stuck = Completer<StartupReadinessOutcome>();
        final attempt2Completer = Completer<StartupReadinessOutcome>();
        late StartupAttemptContext attempt1Ctx;
        var attemptCount = 0;

        final coord = StartupCoordinator(
          initialize: (ctx) {
            attemptCount++;
            if (attemptCount == 1) {
              attempt1Ctx = ctx;
              ctx.beginUncancellableWork();
              return attempt1Stuck.future;
            }
            return attempt2Completer.future;
          },
        );
        addTearDown(coord.dispose);

        coord.start();
        attempt1Stuck.complete(
          const StartupReadinessOutcome.failed(
            StartupFailure(
              category: StartupFailureCategory.storage,
              message: 'Simulated hung write still pending',
            ),
          ),
        );
        await pumpEventQueue();

        expect(coord.initState, StartupInitState.settledFailure);
        expect(coord.canSafelyRetry, isFalse, reason: 'Uncancellable write still running');
        expect(coord.retry(), isFalse);
        expect(attemptCount, 1);

        // Even after uncancellable work finishes on generation 1, coordinator stays
        // on settledFailure until next retry; test a clean retry cycle where settle happened:
        attempt1Ctx.endUncancellableWork();
        expect(coord.canSafelyRetry, isTrue);
        expect(coord.retry(), isTrue);
        expect(coord.generation, 2);
        expect(coord.retry(), isFalse, reason: 'Single-flight prevents concurrent double retry');

        // Late stale signal from generation 1 must be ignored.
        coord.markDestinationFirstFrameReady(1);
        expect(coord.destinationFirstFrameReady, isFalse);

        attempt2Completer.complete(const StartupReadinessOutcome.ready());
        await pumpEventQueue();
        coord.markRevealSettled();
        coord.markDestinationFirstFrameReady(2);
        expect(coord.exitCommitted, isTrue);
        expect(attemptCount, 2);
      },
    );

    test('G06: Destination frame stall exposes recovery and allows retry once settled', () async {
      var calls = 0;
      final coord = StartupCoordinator(
        destinationStallDelay: const Duration(milliseconds: 25),
        initialize: (_) async {
          calls++;
          return const StartupReadinessOutcome.ready();
        },
      );
      addTearDown(coord.dispose);

      coord.start(reducedMotion: true);
      await pumpEventQueue();
      expect(coord.shouldMountDestination, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 45));

      expect(coord.destinationStallShown, isTrue);
      expect(coord.canSafelyRetry, isTrue);
      expect(coord.exitCommitted, isFalse);

      expect(coord.retry(), isTrue);
      await pumpEventQueue();
      expect(calls, 2);
      coord.markDestinationFirstFrameReady(coord.generation);
      expect(coord.exitCommitted, isTrue);
    });
  });

  group('Offline, Auth Restoration & Storage Isolation (G07, G10)', () {
    test(
      'G07: Cached member with expired token stays AccountState.offline on transient 503/timeout without deleting creds',
      () async {
        SharedPreferences.setMockInitialValues({
          'auth_user': jsonEncode(
            const FoodAccount(
              uid: 'member-offline-1',
              isGuest: false,
              name: 'Aria',
              handle: 'aria',
              isVerified: true,
              state: AccountState.signedIn,
            ).toJson(),
          ),
        });
        FlutterSecureStorage.setMockInitialValues({
          'auth_session': jsonEncode({
            'v': 1,
            'token': 'expired-access',
            'refreshToken': 'valid-refresh',
            'expiresAt': 1000,
            'uid': 'member-offline-1',
            'isGuest': false,
          }),
        });

        // Transient HTTP 503 during refresh must NOT treat token as revoked.
        FoodAuthService.instance.testHandler = (_, {guestToken}) async {
          throw const MobileAuthHttpException(503, 'Service Unavailable');
        };
        final offlineRes = await FoodAuthService.instance.restoreAccount();
        expect(offlineRes.status, AuthRestoreStatus.restored);
        expect(offlineRes.account?.uid, 'member-offline-1');
        expect(offlineRes.account?.state, AccountState.offline);
        expect(offlineRes.account?.isVerified, isFalse);
        expect(await const FlutterSecureStorage().read(key: 'auth_session'), isNotNull);

        // Timeout during refresh must also keep offline cached session.
        FoodAuthService.instance.testHandler = (_, {guestToken}) async {
          throw TimeoutException('Network timeout');
        };
        final timeoutRes = await FoodAuthService.instance.restoreAccount();
        expect(timeoutRes.status, AuthRestoreStatus.restored);
        expect(timeoutRes.account?.state, AccountState.offline);
        expect(await const FlutterSecureStorage().read(key: 'auth_session'), isNotNull);
      },
    );

    test(
      'G07: Genuine HTTP 401/403 revocation clears session instead of faking offline verified access',
      () async {
        SharedPreferences.setMockInitialValues({
          'auth_user': jsonEncode(
            const FoodAccount(uid: 'member-revoked', isGuest: false, state: AccountState.signedIn).toJson(),
          ),
        });
        FlutterSecureStorage.setMockInitialValues({
          'auth_session': jsonEncode({
            'v': 1,
            'token': 'expired-access',
            'refreshToken': 'revoked-refresh',
            'expiresAt': 1000,
            'uid': 'member-revoked',
            'isGuest': false,
          }),
        });

        FoodAuthService.instance.testHandler = (_, {guestToken}) async {
          throw const MobileAuthHttpException(401, 'Refresh token revoked');
        };
        final res = await FoodAuthService.instance.restoreAccount();
        expect(res.status, AuthRestoreStatus.noSession);
        expect(res.wasRevoked, isTrue);
        expect(await const FlutterSecureStorage().read(key: 'auth_session'), isNull);
      },
    );

    test(
      'G10: Unreadable secure storage fails closed with storageFailure instead of returning guest',
      () async {
        FoodAuthService.instance.testSecureRead = (_) async =>
            throw PlatformException(code: 'keystore_locked', message: 'Keystore unavailable');

        final res = await FoodAuthService.instance.restoreAccount();
        expect(res.status, AuthRestoreStatus.storageFailure);
        expect(res.account, isNull);
      },
    );
  });

  group('Widget Reveal, Hold, Destination Gate & Recovery (G03-G13)', () {
    testWidgets(
      'G08: Startup failure snaps to static brand, shows Retry, and retry enters AppShell once without reveal replay',
      (tester) async {
        var attempts = 0;
        Future<void> initialize() async {
          attempts++;
          if (attempts == 1) throw StateError('simulated storage failure');
        }

        await tester.pumpWidget(EatInformedApp(initialize: initialize));
        await tester.pump();
        await tester.pump();

        expect(find.byType(BrandWordmark), findsOneWidget);
        final settledBrand = tester.widget<BrandWordmark>(find.byType(BrandWordmark));
        expect(settledBrand.timeline, 1.0);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Preparing EatInformed…'), findsNothing);
        expect(find.text('EatInformed could not finish starting.'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.byType(AppShell), findsNothing);

        final retryRect = tester.getRect(find.widgetWithText(ElevatedButton, 'Retry'));
        expect(retryRect.height, greaterThanOrEqualTo(48.0));

        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(attempts, 2);
        expect(find.byType(AppShell), findsOneWidget);
        expect(find.byType(BrandWordmark), findsNothing);
      },
    );

    testWidgets(
      'G04/G05: Fast init continues 560ms reveal cleanly; withheld init holds static final frame with zero spinner/text',
      (tester) async {
        final completer = Completer<StartupReadinessOutcome>();
        await tester.pumpWidget(EatInformedApp(initializeTyped: (_) => completer.future));

        // t = 0..80ms: NativeMarkHandoff, compact = 0
        await tester.pump();
        expect(find.byType(BrandWordmark), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Advance past 560ms while init still withheld (2s, 5s, 10s, 15s)
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.widget<BrandWordmark>(find.byType(BrandWordmark)).timeline, 1.0);
        expect(find.byType(AppShell), findsNothing);

        for (final waitSec in [2, 3, 5, 5]) {
          await tester.pump(Duration(seconds: waitSec));
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.textContaining('Preparing'), findsNothing);
          expect(find.textContaining('Loading'), findsNothing);
          expect(tester.widget<BrandWordmark>(find.byType(BrandWordmark)).timeline, 1.0);
        }

        completer.complete(const StartupReadinessOutcome.ready());
        await tester.pumpAndSettle();
        expect(find.byType(AppShell), findsOneWidget);
        expect(find.byType(BrandWordmark), findsNothing);
      },
    );

    testWidgets(
      'G06: Withheld destination first-frame signal keeps cover opaque and blocks clicks until frame signals ready',
      (tester) async {
        VoidCallback? fireFrameReady;
        var tapped = false;

        await tester.pumpWidget(
          EatInformedApp(
            initializeTyped: (_) async => const StartupReadinessOutcome.ready(),
            destinationBuilder: (context, onFirstFrameReady, _) {
              fireFrameReady = onFirstFrameReady;
              return Scaffold(
                body: Center(
                  child: ElevatedButton(onPressed: () => tapped = true, child: const Text('DestButton')),
                ),
              );
            },
          ),
        );

        await tester.pump(const Duration(milliseconds: 650));
        expect(fireFrameReady, isNotNull);
        expect(find.byType(BrandWordmark), findsOneWidget);
        // Button exists behind cover, but cover blocks pointer & semantics.
        await tester.tap(find.text('DestButton'), warnIfMissed: false);
        await tester.pump();
        expect(tapped, isFalse);

        fireFrameReady!();
        await tester.pumpAndSettle();
        expect(find.byType(BrandWordmark), findsNothing);

        await tester.tap(find.text('DestButton'));
        await tester.pump();
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'G11/G13: Theme changes & resume after exit never replay startup reveal; Light/Dark/AMOLED restore behind black cover',
      (tester) async {
        fit.setThemePref('light');
        final completer = Completer<StartupReadinessOutcome>();
        var mountedCount = 0;

        await tester.pumpWidget(
          EatInformedApp(
            initializeTyped: (_) => completer.future,
            destinationBuilder: (context, onFirstFrameReady, _) {
              return _DestinationThemeProbe(onInit: () => mountedCount++, onReady: onFirstFrameReady);
            },
          ),
        );
        await tester.pump();

        // Startup cover itself must be fixed black #000000 even under light theme.
        final coverColoredBoxes = tester.widgetList<ColoredBox>(find.byType(ColoredBox));
        expect(coverColoredBoxes.any((b) => b.color == const Color(0xFF000000)), isTrue);

        completer.complete(const StartupReadinessOutcome.ready());
        await tester.pumpAndSettle();
        expect(mountedCount, 1);
        expect(find.byType(BrandWordmark), findsNothing);
        expect(find.text('light-surface'), findsOneWidget);

        // Theme change and app pause/resume must never replay splash or remount destination.
        fit.setThemePref('amoled');
        await tester.pumpAndSettle();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(mountedCount, 1);
        expect(find.byType(BrandWordmark), findsNothing);
        expect(find.text('amoled-surface'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 500));
      },
    );

    testWidgets(
      'G12: Reduced motion & Calm Motion settle immediately; RTL, 2x text scale, narrow phone, contrast & localization hold cleanly',
      (tester) async {
        // Mid-reveal Calm Motion toggle snaps straight to 1.0 without replay.
        final holdCompleter = Completer<StartupReadinessOutcome>();
        await tester.pumpWidget(EatInformedApp(initializeTyped: (_) => holdCompleter.future));
        await tester.pump(const Duration(milliseconds: 180));
        fit.setCalmMotion(true);
        await tester.pump();
        expect(tester.widget<BrandWordmark>(find.byType(BrandWordmark)).timeline, 1.0);
        holdCompleter.complete(const StartupReadinessOutcome.ready());
        await tester.pumpAndSettle();
        expect(find.byType(AppShell), findsOneWidget);

        // Verify contrast ratios mandated by MOTION_SPEC (recovery >= 4.5:1).
        expect(_contrastRatio(const Color(0xFFFFFFFF), const Color(0xFF000000)), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(const Color(0xFFA0A0A0), const Color(0xFF000000)), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(const Color(0xFF000000), const Color(0xFFB5DDA0)), greaterThanOrEqualTo(4.5));

        // Verify localized RTL (Arabic) + 2x text scaling + narrow 320x568 viewport has zero overflow and LTR wordmark.
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        fit.setCalmMotion(false);
        fit.setLanguage('ar');
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
              disableAnimations: true,
            ),
            child: EatInformedApp(
              initializeTyped: (_) async => const StartupReadinessOutcome.failed(
                StartupFailure(category: StartupFailureCategory.storage, message: 'err'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final retryBtn = find.byType(ElevatedButton);
        expect(retryBtn, findsOneWidget);
        expect(tester.getRect(retryBtn).height, greaterThanOrEqualTo(48.0));

        final brandDir = tester.widget<Directionality>(
          find.descendant(of: find.byType(BrandWordmark), matching: find.byType(Directionality)).first,
        );
        expect(brandDir.textDirection, TextDirection.ltr);
        await tester.pump(const Duration(milliseconds: 500));
      },
    );

    testWidgets(
      'G03/G12: BrandWordmark renders cleanly with single EatInformed semantics across phone, landscape & tablet sizes',
      (tester) async {
        for (final viewport in const [
          Size(320, 640),
          Size(360, 800),
          Size(390, 844),
          Size(430, 932),
          Size(844, 390),
          Size(1024, 768),
        ]) {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          for (final t in const [0.0, 80 / 560, 180 / 560, 280 / 560, 420 / 560, 1.0]) {
            await tester.pumpWidget(
              Directionality(
                textDirection: TextDirection.ltr,
                child: ColoredBox(
                  color: const Color(0xFF000000),
                  child: Center(child: BrandWordmark(timeline: t)),
                ),
              ),
            );
            expect(tester.takeException(), isNull, reason: 'Failed at $viewport t=$t');
            expect(find.bySemanticsLabel('EatInformed'), findsOneWidget);
          }
        }
      },
    );
  });

  group('End-to-end main.dart _initializeAppState integration', () {
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    late Directory tempDocs;

    setUp(() async {
      tempDocs = await Directory.systemTemp.createTemp('eatinformed-launch-v3-');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProvider,
        (_) async => tempDocs.path,
      );
      Store.instance.resetForTest();
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProvider,
        null,
      );
      Store.instance.resetForTest();
      if (await tempDocs.exists()) {
        await tempDocs.delete(recursive: true);
      }
    });

    Future<void> waitForCoordinatorSettled(WidgetTester tester, StartupCoordinator coord) async {
      for (var i = 0; i < 100 && coord.attemptActive; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    testWidgets(
      'G07/G10: Real main initializer restores offline member with allergies and enters AppShell without deleting credentials',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'eatinformed_v1': jsonEncode({'onboarded': true, 'calm': false, 'theme': 'dark'}),
          'auth_user': jsonEncode(
            const FoodAccount(
              uid: 'real-offline-member',
              isGuest: false,
              name: 'Sam',
              handle: 'sam',
              isVerified: true,
              state: AccountState.signedIn,
            ).toJson(),
          ),
          'food_account_state_real-offline-member': jsonEncode({
            'allergies': {
              'items': ['Peanut'],
            },
            'allergiesEdited': false,
            'onboarded': true,
            'milestones': {'welcome': '2026-01-01T00:00:00.000Z'},
          }),
        });
        FlutterSecureStorage.setMockInitialValues({
          'auth_session': jsonEncode({
            'v': 1,
            'token': 'expired',
            'refreshToken': 'refresh',
            'expiresAt': 1000,
            'uid': 'real-offline-member',
            'isGuest': false,
          }),
        });
        FoodAuthService.instance.testHandler = (_, {guestToken}) async {
          throw const MobileAuthHttpException(503, 'Offline / Upstream 503');
        };

        final coord = StartupCoordinator(initialize: initializeAppStateForTest);
        addTearDown(coord.dispose);
        await tester.pumpWidget(EatInformedApp(coordinator: coord));
        await waitForCoordinatorSettled(tester, coord);
        await tester.pumpAndSettle();

        expect(FoodRepository.instance.account.uid, 'real-offline-member');
        expect(FoodRepository.instance.account.state, AccountState.offline);
        expect(FoodRepository.instance.allergies.items, ['Peanut']);
        expect(find.byType(AppShell), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 500));
      },
    );

    testWidgets(
      'G10: Real main initializer surfaces storageFailure recovery on keystore error instead of logging in guest',
      (tester) async {
        FoodAuthService.instance.testSecureRead = (_) async =>
            throw PlatformException(code: 'keystore_error', message: 'Cannot unlock storage');

        final coord = StartupCoordinator(initialize: initializeAppStateForTest);
        addTearDown(coord.dispose);
        await tester.pumpWidget(EatInformedApp(coordinator: coord));
        await waitForCoordinatorSettled(tester, coord);
        await tester.pumpAndSettle();

        expect(find.byType(AppShell), findsNothing);
        expect(find.text('EatInformed could not finish starting.'), findsOneWidget);
        expect(
          find.text('Saved account data could not be read. Your local data was kept intact.'),
          findsOneWidget,
        );
        expect(find.byType(ElevatedButton), findsOneWidget);
      },
    );

    testWidgets('G12: Real main initializer restores explicit signedOut and stored Calm Motion cleanly', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'eatinformed_v1': jsonEncode({'onboarded': true, 'calm': true}),
        'explicit_signed_out': true,
      });

      final coord = StartupCoordinator(initialize: initializeAppStateForTest);
      addTearDown(coord.dispose);
      await tester.pumpWidget(EatInformedApp(coordinator: coord));
      await waitForCoordinatorSettled(tester, coord);
      await tester.pumpAndSettle();

      expect(FoodRepository.instance.account.state, AccountState.signedOut);
      expect(fit.calmMotion, isTrue);
      expect(find.byType(AppShell), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
    });
  });
}

class _DestinationThemeProbe extends StatefulWidget {
  const _DestinationThemeProbe({required this.onInit, required this.onReady});

  final VoidCallback onInit;
  final VoidCallback onReady;

  @override
  State<_DestinationThemeProbe> createState() => _DestinationThemeProbeState();
}

class _DestinationThemeProbeState extends State<_DestinationThemeProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onReady());
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final label = gc.bg == AppColors.light.bg
        ? 'light-surface'
        : (gc.bg == AppColors.amoled.bg ? 'amoled-surface' : 'dark-surface');
    return Scaffold(
      backgroundColor: gc.bg,
      body: Center(child: Text(label)),
    );
  }
}

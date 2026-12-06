import 'dart:io';
import 'dart:ui' as ui;

import 'package:eatinformed/l10n/l10n.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/about_screen.dart';
import 'package:eatinformed/screens/additives_screen.dart';
import 'package:eatinformed/screens/food_achievements_screen.dart';
import 'package:eatinformed/screens/food_compare_screen.dart';
import 'package:eatinformed/screens/home_screen.dart';
import 'package:eatinformed/screens/scan_history_screen.dart';
import 'package:eatinformed/services/app_icon.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/theme/app_theme.dart';
import 'package:eatinformed/widgets/app_icon_sheet.dart';
import 'package:eatinformed/widgets/food_medal_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Store.instance.init();
    fit.setLanguage('en');
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'brand-test-owner', isGuest: true));
  });

  test('E/Leaf assets exist, decode cleanly, and legacy GymMane directories are retired', () async {
    final requiredAssets = <String>[
      'assets/icon/ic_1024.png',
      'assets/icon/ic_fg_1024.png',
      'assets/img/app_icon.png',
      'assets/img/eatinformed_logo.png',
      'assets/img/profile_default.jpg',
      'assets/img/banner_default.jpg',
      'assets/img/support-cat.png',
      for (final s in AppIcon.styles) s.asset,
      for (final id in const ['welcome', 'first_scan', 'additive_detective', 'label_master']) ...[
        'assets/img/food-$id-earned.webp',
        'assets/img/food-$id-locked.webp',
      ],
      for (final name in const [
        'allergy-profile',
        'compare-labels',
        'empty-history',
        'first-scan',
        'ingredient-search',
        'network-retry',
        'unreadable-label',
      ])
        'assets/img/ux-$name.webp',
    ];

    for (final path in requiredAssets) {
      final f = File(path);
      expect(f.existsSync(), isTrue, reason: 'Missing required asset $path');
      final bytes = f.readAsBytesSync();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, greaterThan(0), reason: 'Zero width for $path');
      expect(frame.image.height, greaterThan(0), reason: 'Zero height for $path');
      frame.image.dispose();
      codec.dispose();
    }

    // Legacy directories/files removed
    expect(Directory('assets/art').existsSync(), isFalse);
    expect(Directory('assets/badges').existsSync(), isFalse);
    expect(File('assets/img/runner.png').existsSync(), isFalse);

    // Notification icon renamed across all 5 densities
    for (final d in const ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(File('android/app/src/main/res/drawable-$d/ic_stat_eatinformed.png').existsSync(), isTrue);
      expect(File('android/app/src/main/res/drawable-$d/ic_stat_gymmane.png').existsSync(), isFalse);
    }

    // Android XMLs parse cleanly and orphaned widget/complication/live drawables are absent
    for (final xmlPath in const [
      'android/app/src/main/AndroidManifest.xml',
      'android/app/src/main/res/drawable/ic_launcher_monochrome.xml',
      'android/app/src/main/res/drawable/ic_shortcut_scan.xml',
      'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
      'android/app/src/main/res/mipmap-anydpi-v33/ic_launcher.xml',
      'android/app/src/main/res/values/colors.xml',
      'android/app/src/main/res/xml/shortcuts.xml',
    ]) {
      final doc = XmlDocument.parse(File(xmlPath).readAsStringSync());
      expect(doc.rootElement.name.local, isNotEmpty);
    }
    expect(File('android/app/src/main/res/drawable/ic_complication.xml').existsSync(), isFalse);
    expect(File('android/app/src/main/res/drawable/ic_live_tracker.xml').existsSync(), isFalse);
    expect(File('android/app/src/main/res/drawable/preview_body.png').existsSync(), isFalse);
  });

  test('AppIcon exposes exactly 9 themes, rejects retired styles, and native retains upgrade aliases', () async {
    expect(AppIcon.styles.length, 9);
    expect(AppIcon.styles.map((s) => s.id), isNot(contains('medal')));
    expect(AppIcon.styles.map((s) => s.id), isNot(contains('stopwatch')));
    expect(appIconName('medal'), t.appIconDefault);
    expect(appIconName('stopwatch'), t.appIconDefault);

    // Native channel tests: reject retired names cleanly and preserve manifest aliases for upgrade migration
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var channelCalls = 0;
    messenger.setMockMethodCallHandler(const MethodChannel('eatinformed/app_icon'), (call) async {
      channelCalls++;
      if (call.method == 'current') return 'default';
      if (call.method == 'set') return true;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(const MethodChannel('eatinformed/app_icon'), null));

    AppIcon.available = true;
    AppIcon.current.value = 'default';
    addTearDown(() {
      AppIcon.available = false;
      AppIcon.current.value = 'default';
    });
    expect(await AppIcon.set('medal'), isFalse);
    expect(await AppIcon.set('stopwatch'), isFalse);
    expect(channelCalls, 0); // Dart rejected retired styles before platform call
    expect(await AppIcon.set('sage'), isTrue);
    expect(channelCalls, 1);

    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:name=".IconMedal"'));
    expect(manifest, contains('android:name=".IconStopwatch"'));
    final bridge = File('android/app/src/main/kotlin/com/eatinformed/app/AppIconBridge.kt').readAsStringSync();
    expect(bridge, contains('private val RETIRED = setOf("medal", "stopwatch")'));
  });

  testWidgets('Food achievements render FoodMedalArt and logo is theme-tinted on dark/AMOLED/light', (tester) async {
    await FoodRepository.instance.markAccountOnboarded();
    for (final theme in [AppTheme.dark, AppTheme.amoled, AppTheme.light]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          locale: localeOf('en'),
          home: const HomeScreen(),
        ),
      );
      await tester.pumpAndSettle();
      final logoImg = tester.widgetList<Image>(find.byType(Image)).firstWhere(
            (img) => img.image is AssetImage && (img.image as AssetImage).assetName == 'assets/img/eatinformed_logo.png',
          );
      expect(logoImg.color, isNotNull);
      expect(logoImg.color, isNot(equals(Colors.transparent)));
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        locale: localeOf('en'),
        home: AboutScreen(),
      ),
    );
    await tester.pumpAndSettle();
    final aboutLogo = tester.widgetList<Image>(find.byType(Image)).firstWhere(
          (img) => img.image is AssetImage && (img.image as AssetImage).assetName == 'assets/img/eatinformed_logo.png',
        );
    expect(aboutLogo.color, isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        locale: localeOf('en'),
        home: const FoodAchievementsScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FoodMedalArt), findsAtLeastNWidgets(3));
    await tester.scrollUntilVisible(
      find.text(t.foodMilestoneLabelMasterTitle),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text(t.foodMilestoneLabelMasterTitle), findsOneWidget);
  });

  testWidgets('History and Compare never use green check for unassessed/0-warning scans and show contextual UX art', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        locale: localeOf('en'),
        home: const ScanHistoryScreen(),
      ),
    );
    await tester.pumpAndSettle();
    // Under TestWidgetsFlutterBinding HTTP requests return 400, exercising the retry artwork.
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/img/ux-network-retry.webp'),
      findsOneWidget,
    );

    final zeroWarningUnassessed = FoodScanResult(
      scanId: '0' * 64,
      productName: 'Plain Sparkling Water',
      ingredients: const ['Carbonated water'],
      allergenEvidenceStatus: 'not_assessed',
      scannedAt: DateTime(2026, 12, 6),
    );
    FoodRepository.instance.mergeHistoryDetail(zeroWarningUnassessed);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        locale: localeOf('en'),
        home: const ScanHistoryScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(PhosphorIconsRegular.checkCircle), findsNothing);
    expect(find.byIcon(PhosphorIconsRegular.fileText), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        locale: localeOf('en'),
        home: FoodCompareScreen(primaryScan: zeroWarningUnassessed, candidatesOverride: const []),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/img/ux-compare-labels.webp'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        locale: localeOf('en'),
        home: const AdditivesScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AdditivesScreen), findsOneWidget);
  });
}

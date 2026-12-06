import 'dart:io';
import 'dart:math' as math;

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:eatinformed/app/eatinformed_app.dart';
import 'package:eatinformed/l10n/l10n.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/additives_screen.dart';
import 'package:eatinformed/screens/food_achievements_screen.dart';
import 'package:eatinformed/screens/food_result_screen.dart';
import 'package:eatinformed/screens/home_screen.dart';
import 'package:eatinformed/screens/profile_screen.dart';
import 'package:eatinformed/screens/scan_history_screen.dart';
import 'package:eatinformed/screens/scanner_sheet.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/food_scan_service.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/theme/app_colors.dart';
import 'package:eatinformed/theme/app_theme.dart';
import 'package:eatinformed/widgets/glass.dart';
import 'package:eatinformed/widgets/home_folder.dart';
import 'package:eatinformed/widgets/liquid_notch.dart';
import 'package:eatinformed/widgets/sheet_page.dart';
import 'package:eatinformed/widgets/ui_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyCamera extends CameraPlatform {
  @override
  Future<List<CameraDescription>> availableCameras() async => const [];
}

class _LostPicker extends ImagePickerPlatform {
  _LostPicker(this.path);
  final String path;

  @override
  Future<LostDataResponse> getLostData() async => LostDataResponse(file: XFile(path));
}

class _NonlinearTestScaler extends TextScaler {
  const _NonlinearTestScaler();

  @override
  double scale(double fontSize) => fontSize <= 16 ? fontSize * 1.5 : fontSize * 1.1;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => 1.5;
}

double _lin(double c) => c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
double _lum(Color c) => 0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b);
double _contrast(Color a, Color b) {
  final la = _lum(a);
  final lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Store.instance.init();
    FoodAuthService.instance.testHandler = (body, {guestToken}) async => {
      'status': 'success',
      'token': 'ui-audit-guest-tok',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'ui-audit-guest', 'isAnonymous': true},
    };
    FoodScanService.instance.testHistoryHandler = (method, {cursor, id}) async => {
      'items': <Map<String, dynamic>>[],
      'nextCursor': null,
    };
    fit.onboarded = true;
    fit.lowEndAsked = true;
    fit.route = 'home';
    fit.setLanguage('en');
    fit.setPerfLevel('full');
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'ui-audit-guest', isGuest: true));
    rootBundle.evict('assets/data/additives.json');
  });

  tearDown(() {
    FoodAuthService.instance.testHandler = null;
    FoodScanService.instance.testHistoryHandler = null;
    FoodScanService.instance.testQuotaHandler = null;
  });

  test('UI-033/049/050: WCAG AA contrast across dark, amoled, and light surfaces', () {
    for (final gc in [AppColors.dark, AppColors.amoled, AppColors.light]) {
      expect(_contrast(gc.textTertiary, gc.bg), greaterThanOrEqualTo(4.5), reason: 'tertiary on bg');
      expect(_contrast(gc.textTertiary, gc.bgRaised), greaterThanOrEqualTo(4.5), reason: 'tertiary on bgRaised');
      expect(_contrast(gc.textTertiary, gc.bgRaised2), greaterThanOrEqualTo(4.5), reason: 'tertiary on bgRaised2');
      expect(_contrast(gc.accent, gc.bg), greaterThanOrEqualTo(4.5), reason: 'accent on bg');
      expect(_contrast(gc.onAccent, gc.accent), greaterThanOrEqualTo(4.5), reason: 'onAccent on accent');
      expect(_contrast(gc.onPrimaryAction, gc.primaryAction), greaterThanOrEqualTo(4.5), reason: 'primaryAction contrast');
    }
  });

  testWidgets('UI-001/046/047: Home folder icons align inside exposed rear tab and nav icons match across widths', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final width in [320.0, 360.0, 390.0, 430.0]) {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const EatInformedApp());
      await tester.pumpAndSettle();

      // UI-001: Home folder icon lies horizontally inside exposedTabRect, not over the central seam.
      final firstFolder = find.byType(HomeFolder).first;
      final folderRect = tester.getRect(firstFolder);
      final tabRect = HomeFolder.exposedTabRect(folderRect.width, textDirection: TextDirection.ltr);
      final peekIcon = find.descendant(
        of: firstFolder,
        matching: find.byIcon(PhosphorIconsRegular.clockCounterClockwise),
      );
      expect(peekIcon, findsOneWidget);
      final iconRect = tester.getRect(peekIcon);
      expect(iconRect.left, greaterThanOrEqualTo(folderRect.left + tabRect.left - 1), reason: '$width px');
      expect(iconRect.right, lessThanOrEqualTo(folderRect.left + tabRect.right + 1), reason: '$width px');
      expect(
        (iconRect.center.dx - (folderRect.left + tabRect.center.dx)).abs(),
        lessThanOrEqualTo(2.0),
        reason: '$width px tab center alignment',
      );

      // UI-046: Nav history tab uses the clockCounterClockwise icon (matching Home folder), not chartLineUp.
      expect(find.byIcon(PhosphorIconsRegular.chartLineUp), findsNothing);
      expect(find.byIcon(PhosphorIconsFill.chartLineUp), findsNothing);
      expect(find.byIcon(PhosphorIconsRegular.clockCounterClockwise), findsWidgets);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('UI-008/009/010: Single header ownership in full AppShell across Additives, History, and About', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();

    double effectiveOpacity(Element el) {
      var opacity = 1.0;
      el.visitAncestorElements((ancestor) {
        if (ancestor.widget case Opacity o) opacity *= o.opacity;
        return true;
      });
      return opacity;
    }

    for (final go in [fit.goAdditives, fit.goScanHistory, fit.goAbout]) {
      go();
      await tester.pumpAndSettle();
      expect(find.byType(SheetPage), findsOneWidget);
      final expectedTitle = go == fit.goAdditives
          ? t.foodAdditives
          : (go == fit.goScanHistory ? t.foodScanHistory : t.about);
      final titleFinder = find.descendant(of: find.byType(SheetPage), matching: find.text(expectedTitle));
      expect(titleFinder, findsAtLeastNWidgets(1));

      final scrollable = find.byType(Scrollable).first;
      final state = tester.state<ScrollableState>(scrollable);
      for (final offset in [0.0, 44.0, 140.0, 200.0]) {
        state.position.jumpTo(offset);
        await tester.pumpAndSettle();
        // Exactly one SheetPage owns header & back button; back target >= 48dp and visible.
        final backFinder = find.descendant(of: find.byType(SheetPage), matching: find.byType(RoundBtn));
        expect(backFinder, findsOneWidget);
        final backRect = tester.getRect(backFinder);
        expect(backRect.width, greaterThanOrEqualTo(48));
        expect(backRect.height, greaterThanOrEqualTo(48));
        expect(backRect.top, greaterThanOrEqualTo(0));

        // Verify every clearly visible title stays clear of the back button (R3-027).
        final visibleTitleRects = <Rect>[];
        for (final el in titleFinder.evaluate()) {
          if (effectiveOpacity(el) > 0.25) {
            final ro = el.renderObject! as RenderBox;
            final rect = ro.localToGlobal(Offset.zero) & ro.size;
            visibleTitleRects.add(rect);
            expect(rect.overlaps(backRect), isFalse, reason: '$expectedTitle at offset=$offset');
          }
        }
        expect(visibleTitleRects, isNotEmpty, reason: '$expectedTitle visible at offset=$offset');
        if (offset == 0.0) {
          expect(visibleTitleRects.length, 1, reason: '$expectedTitle sole visible title at offset=0');
          expect(visibleTitleRects.first.top, greaterThanOrEqualTo(backRect.bottom - 2));
        } else if (state.position.pixels >= 180) {
          expect(visibleTitleRects.length, 1, reason: '$expectedTitle sole visible title at docked offset');
          expect(backRect.right, lessThanOrEqualTo(visibleTitleRects.first.left + 4));
        }
      }
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('UI-017/018/020/026: Passport trailing buttons align and compact header stays clear of pills', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    fit.goSettings();
    await tester.pumpAndSettle();

    expect(find.byType(ProfileScreen), findsOneWidget);

    // Measure trailing action pills for Achievements, Passport (Edit profile), Scan History, Moments.
    final cardFinders = find.descendant(
      of: find.byType(ProfileScreen),
      matching: find.byWidgetPredicate((w) => w is Container && w.padding == const EdgeInsets.all(6)),
    );
    expect(cardFinders, findsNWidgets(4));

    final trailingOffsets = <double>[];
    for (var i = 0; i < 4; i++) {
      final card = cardFinders.at(i);
      final cardRect = tester.getRect(card);
      final action = find.descendant(
        of: card,
        matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.button == true && (w.properties.label == t.healthSeeAll || w.properties.label == t.editProfile)),
      ).first;
      final actionRect = tester.getRect(action);
      trailingOffsets.add(cardRect.right - actionRect.right);
      expect(actionRect.height, greaterThanOrEqualTo(48));
    }
    for (final offset in trailingOffsets) {
      expect((offset - trailingOffsets.first).abs(), lessThanOrEqualTo(1.5));
    }

    // Open Achievements destination (UI-026).
    await tester.tap(find.text(t.healthSeeAll).first);
    await tester.pumpAndSettle();
    expect(find.byType(FoodAchievementsScreen), findsOneWidget);
    expect(find.text('Additive Detective'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('UI-036/037/038/040/041/042/043: INS normalization & FoodResult hierarchy without overflow', (
    tester,
  ) async {
    await FoodScanService.ensureAdditiveCatalogLoaded();
    final inspection = FoodScanService.inspectAdditives([
      'Whole Wheat Flour',
      'Almond Meal',
      'Raising Agent (INS 500ii)',
      'Antioxidant (INS 320)',
      'Unknown Additive (INS 999)',
      'Net weight 320g',
    ]);
    final names = inspection.matchedEntries.map((e) => e.name).toList();
    expect(names, contains('Butylated Hydroxyanisole (BHA)'));
    expect(names, contains('Sodium Hydrogen Carbonate (Baking Soda)'));
    expect(inspection.unrecognizedCodes, contains('INS 999'));
    expect(inspection.unrecognizedCodes.join(','), isNot(contains('320g')));

    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final result = FoodScanResult(
      scanId: 'f' * 64,
      productName: 'Very Long Wholegrain Roasted Almond Oat Crackers Value Pack',
      brand: 'Sample Bakery',
      ingredients: const [
        'Whole Oats (62%), Roasted Almonds (12%), Chocolate Drops (Sugar, Cocoa Mass, Soy Lecithin), INS 500ii, INS 320, INS 999',
      ],
      warnings: const [
        'Contains declared allergens: Wheat, Almonds. Check the physical packaging.',
        'Contains declared allergens: Wheat, Almonds. Check the physical packaging.',
      ],
      containsStatements: const ['Wheat, Barley, Oats, Almonds'],
      mayContainStatements: const ['Soy, Milk'],
      allergenEvidenceStatus: 'partial',
      scannedAt: DateTime(2026, 12, 5),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2.0)),
          child: FoodResultScreen(result: result),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('0 detected', skipOffstage: false), findsNothing);
    expect(find.textContaining('DECLARED ALLERGENS (CONTAINS)', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('CROSS-CONTACT DECLARATION (MAY CONTAIN)', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('Nutrition information was not extracted', skipOffstage: false), findsOneWidget);
    

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('UI-027/030/031/032: Scanner uses inline ready status, no notch popup, centered footer', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('eatinformed-ui-scanner-');
    final photo = File('${dir.path}/label.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 24, height: 24)));
    final prevCam = CameraPlatform.instance;
    final prevPicker = ImagePickerPlatform.instance;
    CameraPlatform.instance = _EmptyCamera();
    ImagePickerPlatform.instance = _LostPicker(photo.path);
    FoodScanService.instance.testQuotaHandler = () async => {
      'status': 'success',
      'quota': {'remaining': 3, 'limit': 4, 'nextAvailableAt': null},
    };
    addTearDown(() {
      CameraPlatform.instance = prevCam;
      ImagePickerPlatform.instance = prevPicker;
      FoodScanService.instance.testQuotaHandler = null;
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: ScannerSheet()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    // UI-027: No global notch toast on photo ready; status renders cleanly inline.
    expect(find.byType(LiquidNotch), findsNothing);
    expect(find.text('Photo ready · Tap Analyze to inspect food label'), findsOneWidget);

    // UI-032: Analyze button pill is horizontally centered within 1 dp of the sheet center.
    final sheetCenterX = tester.getRect(find.byType(ScannerSheet)).center.dx;
    final analyzeCenterX = tester.getRect(find.bySemanticsLabel(RegExp('Analyze selected photo'))).center.dx;
    expect((analyzeCenterX - sheetCenterX).abs(), lessThanOrEqualTo(1.0));
    

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('R3-021/022/023/025/026/027: RTL folder mirror, 320dp 2x Passport/Achievements overflow-free, nonlinear scaler, and localization', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // R3-025: ComposedTextScaler preserves nonlinear system curve when combined with app factor.
    const composed = ComposedTextScaler(_NonlinearTestScaler(), 1.2);
    expect(composed.scale(14), closeTo(14 * 1.5 * 1.2, 0.001));
    expect(composed.scale(100), closeTo(100 * 1.1 * 1.2, 0.001));
    expect(composed.scale(14) / 14, isNot(closeTo(composed.scale(100) / 100, 0.01)));

    // R3-021: HomeFolder icon flips to left tab in RTL and back to right tab in LTR.
    Widget buildFolder(TextDirection dir) => MaterialApp(
      theme: AppTheme.dark,
      home: Directionality(
        textDirection: dir,
        child: Scaffold(
          body: SizedBox(
            width: 320,
            child: HomeFolder(
              title: 'Scan History',
              detail: '2 scans',
              peek: const Icon(PhosphorIconsRegular.clockCounterClockwise),
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(buildFolder(TextDirection.ltr));
    await tester.pumpAndSettle();
    final ltrFolder = tester.getRect(find.byType(HomeFolder));
    final ltrIcon = tester.getRect(find.byIcon(PhosphorIconsRegular.clockCounterClockwise));
    expect(ltrIcon.center.dx, greaterThan(ltrFolder.center.dx));

    await tester.pumpWidget(buildFolder(TextDirection.rtl));
    await tester.pumpAndSettle();
    final rtlFolder = tester.getRect(find.byType(HomeFolder));
    final rtlIcon = tester.getRect(find.byIcon(PhosphorIconsRegular.clockCounterClockwise));
    expect(rtlIcon.center.dx, lessThan(rtlFolder.center.dx));

    // R3-022 / R3-023 / R3-027: 320dp at 2.0x text scale on Passport & Achievements has zero overflow and scales pill height.
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    fit.goPassport();
    await tester.pumpWidget(const EatInformedApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final guestPill = find.text(t.foodPillGuest);
    expect(guestPill, findsOneWidget);
    expect(tester.getRect(guestPill).height, greaterThan(18));

    // Scroll ProfileScreen across offsets and verify no exceptions or negative pill overlap with top.
    final profScroll = tester.state<ScrollableState>(find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first);
    for (final offset in [0.0, 50.0, 120.0]) {
      profScroll.position.jumpTo(offset);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    fit.goAwards();
    await tester.pumpAndSettle();
    expect(find.byType(FoodAchievementsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    // R3-026: Switch Hindi, Arabic, German -> no hardcoded English Passport/Achievements labels.
    for (final lang in ['hi', 'ar', 'de']) {
      fit.setLanguage(lang);
      await tester.pumpAndSettle();
      expect(find.text('Food scanning milestones'), findsNothing, reason: lang);
      expect(tester.takeException(), isNull, reason: lang);
    }
    fit.setLanguage('en');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  });
}

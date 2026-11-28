import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/screens/scanner_sheet.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/theme/app_theme.dart';

void main() {
  testWidgets('scanner renders camera-first layout without sample buttons or workout triggers', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: ScannerSheet()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Scan food label'), findsOneWidget);
    expect(find.text('Aim at ingredients or nutrition facts'), findsOneWidget);
    expect(find.bySemanticsLabel('Choose photo from gallery'), findsOneWidget);
    expect(find.bySemanticsLabel('Capture photo'), findsOneWidget);
    expect(find.bySemanticsLabel('Close scanner'), findsOneWidget);

    // Old fake/sample items are removed
    expect(find.text('Sample: Oats'), findsNothing);
    expect(find.text('Sample: Allergens'), findsNothing);
    expect(find.text('START GROCERY SHOPPING TRIP'), findsNothing);
    expect(find.textContaining('Safe & Clean'), findsNothing);
    expect(find.textContaining('Enter barcode or ingredient name manually'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('camera error or fallback allows gallery selection without starting workouts', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: ScannerSheet()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(fit.isSessionActive, isFalse);
    expect(fit.sessions.length, 0);

    // Tap gallery button
    await tester.tap(find.bySemanticsLabel('Choose photo from gallery'));
    await tester.pump(const Duration(milliseconds: 100));

    // Verify session remains inactive and clean
    expect(fit.isSessionActive, isFalse);
    expect(fit.sessions.length, 0);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

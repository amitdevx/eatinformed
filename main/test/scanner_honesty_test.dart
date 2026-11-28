import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/screens/scanner_sheet.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/theme/app_theme.dart';

void main() {
  testWidgets('scanner identifies preview and sample actions without workout entry', (tester) async {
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

    expect(find.text('Preview only · analysis is not connected'), findsOneWidget);
    expect(find.text('Sample: Oats'), findsOneWidget);
    expect(find.text('Sample: Allergens'), findsOneWidget);
    expect(find.text('START GROCERY SHOPPING TRIP'), findsNothing);
    expect(find.textContaining('Safe & Clean'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sample buttons do not create workout sessions or modify history', (tester) async {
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

    // Tap Sample Oats
    await tester.tap(find.text('Sample: Oats'));
    await tester.pump();
    expect(fit.isSessionActive, isFalse);
    expect(fit.sessions.length, 0);

    // Tap Sample Allergens
    await tester.tap(find.text('Sample: Allergens'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(fit.isSessionActive, isFalse);
    expect(fit.sessions.length, 0);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual barcode search handles submission without fabricated safety verdict', (tester) async {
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

    final inputFinder = find.byType(TextField);
    expect(inputFinder, findsOneWidget);

    await tester.enterText(inputFinder, '0123456789');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    // No workout session triggered, no fabricated safe verdicts
    expect(fit.isSessionActive, isFalse);
    expect(find.textContaining('100% Safe'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

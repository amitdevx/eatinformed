import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/screens/additives_screen.dart';
import 'package:eatinformed/theme/app_theme.dart';

void main() {
  testWidgets('additives search uses food names and codes', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: AdditivesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'E407');
    await tester.pumpAndSettle();
    expect(find.text('Carrageenan'), findsOneWidget);
    expect(find.text('Polysorbate 80'), findsNothing);
    await tester.enterText(find.byType(TextField), 'E-129');
    await tester.pumpAndSettle();
    expect(find.text('Allura Red AC (Red 40)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'no-such-ingredient');
    await tester.pumpAndSettle();
    expect(find.text('No matching additives.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'हिंदी');
    await tester.pumpAndSettle();
    expect(find.text('No matching additives.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '!!!');
    await tester.pumpAndSettle();
    expect(find.text('No matching additives.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

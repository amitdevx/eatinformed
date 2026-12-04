import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/app/app_shell.dart';
import 'package:eatinformed/app/eatinformed_app.dart';

void main() {
  testWidgets('startup failure is visible and retry enters the app', (tester) async {
    var attempts = 0;
    Future<void> initialize() async {
      attempts++;
      if (attempts == 1) throw StateError('simulated storage failure');
    }

    await tester.pumpWidget(EatInformedApp(initialize: initialize));
    await tester.pump();
    await tester.pump();

    expect(find.text('EatInformed could not finish starting.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();

    expect(attempts, 2);
    expect(find.byType(AppShell), findsOneWidget);
  });
}

import 'package:eatinformed/widgets/liquid_notch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('long scan errors wrap inside the notch at narrow width', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late BuildContext pageContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            pageContext = context;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    );
    const message =
        'Food analysis could not complete because the service timed out. Please try the same photo again later.';
    showNotchToast(pageContext, message, sound: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    final notch = tester.widget<LiquidNotch>(find.byType(LiquidNotch));
    expect(notch.extraHeight, greaterThan(0));
    final title = tester.widget<Text>(find.text(message));
    expect(title.maxLines, greaterThan(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

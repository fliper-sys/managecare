import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/presentation/industry_specific/gas/screens/petroleum_badge_guide_screen.dart';

void main() {
  testWidgets('badge guide explains the upload, approval, and stock flow',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PetroleumBadgeGuideScreen()),
    );

    expect(find.text('Fuel stock and badge guide'), findsOneWidget);
    expect(find.text('A badge is a stock batch, not a pump or a person.'),
        findsOneWidget);
    expect(find.text('Set up fuel stock'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -650));
    await tester.pumpAndSettle();
    expect(find.text('Submit the shift readings'), findsOneWidget);
    expect(find.text('Approval records the sale'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -650));
    await tester.pumpAndSettle();
    expect(find.text('Check the sale and movement'), findsOneWidget);
    expect(find.text('Use a tank dip to reconcile'), findsOneWidget);
  });
}

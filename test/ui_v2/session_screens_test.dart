import 'package:business_manager/design/app_tokens.dart';
import 'package:business_manager/shared_features/session/session.dart';
import 'package:business_manager/shared_features/session/session_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
      theme: ThemeData(extensions: [AppTokens.light]),
      home: child,
    );

void main() {
  final b = BusinessRef(id: 'b1', name: 'Mama Ngozi Stores', type: 'retail', planEnd: DateTime(2026, 10, 3));

  testWidgets('expired screen names the business and date, and acts', (tester) async {
    var renewed = false;
    var switched = false;
    await tester.pumpWidget(_app(ExpiredPlanScreen(
      business: b,
      profile: null,
      onRenew: () => renewed = true,
      onSwitch: () => switched = true,
    )));
    expect(find.textContaining('Mama Ngozi Stores needs a plan'), findsOneWidget);
    expect(find.textContaining('3 Oct 2026'), findsOneWidget);
    await tester.tap(find.text('Renew plan'));
    await tester.tap(find.text('Switch business'));
    expect(renewed, isTrue);
    expect(switched, isTrue);
  });

  testWidgets('unknown type screen offers to continue', (tester) async {
    var go = false;
    await tester.pumpWidget(_app(UnknownTypeScreen(business: b, onContinue: () => go = true)));
    expect(find.textContaining('What kind of business'), findsOneWidget);
    await tester.tap(find.text('Continue to dashboard'));
    expect(go, isTrue);
    expect(find.text('Switch business'), findsNothing);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/design/components/odometer_text.dart';
import 'package:business_manager/design/notify.dart';
import 'package:business_manager/design/status_island.dart';

Widget _host(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

String _fmt(double v) => v.round().toString();

void main() {
  testWidgets('odometer rolls from the previous value, not from zero', (tester) async {
    Widget build(double v) => _host(OdometerText(value: v, startFrom: v, format: _fmt, style: const TextStyle()));
    await tester.pumpWidget(build(4000));
    expect(find.text('4000'), findsOneWidget);
    await tester.pumpWidget(build(6500));
    await tester.pump(const Duration(milliseconds: 100));
    final shown = int.parse(tester.widget<Text>(find.byType(Text)).data!);
    expect(shown, greaterThanOrEqualTo(4000));
    expect(shown, lessThan(6500));
    await tester.pumpAndSettle();
    expect(find.text('6500'), findsOneWidget);
  });

  testWidgets('odometer shows the final value at once when motion is reduced', (tester) async {
    await tester.pumpWidget(_host(OdometerText(value: 900, format: _fmt, style: const TextStyle()), reduce: true));
    await tester.pump();
    expect(find.text('900'), findsOneWidget);
  });

  testWidgets('notify shows the island with title and subtitle, then clears', (tester) async {
    await tester.pumpWidget(_host(Builder(
      builder: (c) => TextButton(onPressed: () => notify(c, 'Sale deleted', subtitle: 'Stock restored', tone: IslandTone.info), child: const Text('go')),
    )));
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Sale deleted'), findsOneWidget);
    expect(find.text('Stock restored'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Sale deleted'), findsNothing);
  });
}

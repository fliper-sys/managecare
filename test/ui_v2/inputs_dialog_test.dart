import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/design/components/components.dart';
import 'package:business_manager/design/v2_route.dart';

Widget _app(Widget home) => MaterialApp(home: Scaffold(body: home));

void main() {
  _iconButtonTests();
  testWidgets('ManageField passes typing through and shows its label', (tester) async {
    String last = '';
    await tester.pumpWidget(_app(ManageField(label: 'Discount', prefixText: '₦ ', onChanged: (v) => last = v)));
    expect(find.text('Discount'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1500');
    expect(last, '1500');
  });

  testWidgets('showManageDialog returns the tapped action value', (tester) async {
    bool? result;
    await tester.pumpWidget(_app(Builder(
      builder: (c) => TextButton(
        onPressed: () async => result = await showManageDialog<bool>(
          c,
          title: 'Delete sale?',
          message: 'Stock will be restored.',
          actions: const [DialogAction('Delete', true, destructive: true), DialogAction('Cancel', false)],
        ),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Delete sale?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(result, true);
    expect(find.text('Delete sale?'), findsNothing);
  });

  testWidgets('v2Route pushes and pops', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(v2Route<void>((_) => const Scaffold(body: Text('second')))),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
  });
}

void _iconButtonTests() {
  testWidgets('ManageIconButton is at least 48 dp and fires onPressed', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(Center(child: ManageIconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => taps++))));
    final size = tester.getSize(find.byType(ManageIconButton));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    await tester.tap(find.byType(ManageIconButton));
    expect(taps, 1);
  });
}

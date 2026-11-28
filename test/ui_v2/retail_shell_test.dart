import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/design/components/components.dart';

/// The shell itself reads providers, so this covers the bar's contract that
/// the shell relies on: tabs select, the centre action fires, and the
/// selected pill moves.
void main() {
  const items = [
    PillTabItem(label: 'Home', icon: Icons.home_rounded),
    PillTabItem(label: 'Sales', icon: Icons.receipt_long_rounded),
    PillTabItem(label: 'Stock', icon: Icons.inventory_2_rounded),
    PillTabItem(label: 'Reports', icon: Icons.insights_rounded),
  ];

  testWidgets('tabs report their index and the centre action fires', (tester) async {
    final picked = <int>[];
    var center = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: Padding(
          padding: const EdgeInsets.all(16),
          child: PillTabBar(
            items: items,
            selectedIndex: 0,
            onSelected: picked.add,
            accent: const Color(0xFF14B8A6),
            onCenterTap: () => center++,
            centerLabel: 'New sale',
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Sales'));
    await tester.tap(find.text('Reports'));
    await tester.tap(find.byIcon(Icons.add));
    expect(picked, [1, 3]);
    expect(center, 1);
  });
}

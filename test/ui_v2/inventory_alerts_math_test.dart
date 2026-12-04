import 'package:business_manager/features/inventory/inventory_alerts_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('percent and fill', () {
    expect(stockPercent(5, 20), 25);
    expect(stockPercent(5, 0), 100);
    expect(stockFill(30, 20), 1);
    expect(stockFill(0, 20), 0);
  });
  test('tabs', () {
    expect(matchesTab('critical', AlertTab.all), isTrue);
    expect(matchesTab('warning', AlertTab.critical), isFalse);
    expect(matchesTab('warning', AlertTab.warning), isTrue);
    expect(matchesTab('normal', AlertTab.warning), isFalse);
  });
}

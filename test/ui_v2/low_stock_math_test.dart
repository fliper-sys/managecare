import 'package:business_manager/features/inventory/low_stock_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('health bands', () {
    expect(healthLevel(0), HealthLevel.healthy);
    expect(healthLevel(5), HealthLevel.caution);
    expect(healthLevel(20.1), HealthLevel.warning);
    expect(healthLevel(51), HealthLevel.critical);
  });
  test('suggested reorder', () {
    expect(suggestedReorder(quantity: 3, threshold: 10), 7);
    expect(suggestedReorder(quantity: 12, threshold: 10), 1);
  });
  test('threshold clamps', () {
    expect(clampThreshold(0), 1);
    expect(clampThreshold(250), 100);
    expect(clampThreshold(9.6), 10);
  });
}

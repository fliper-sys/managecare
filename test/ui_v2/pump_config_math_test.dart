import 'package:business_manager/features/fuel/config/pump_config_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('next pump number follows the highest numeric one', () {
    expect(nextPumpNumber(const []), '1');
    expect(nextPumpNumber([{'pumpNumber': '1'}, {'pumpNumber': 4}, {'pumpNumber': 'A'}]), '5');
  });

  test('blockers keep the empty product id bug out', () {
    expect(pumpBlocker(number: ' ', productId: 'p1'), isNotNull);
    expect(pumpBlocker(number: '1', productId: null), isNotNull);
    expect(pumpBlocker(number: '1', productId: ''), isNotNull);
    expect(pumpBlocker(number: '1', productId: 'p1'), isNull);
  });

  test('duplicate numbers are found, except for the pump being edited', () {
    final pumps = [{'id': 'a', 'pumpNumber': '2'}, {'id': 'b', 'pumpNumber': '3'}];
    expect(pumpNumberTaken('2', pumps), isTrue);
    expect(pumpNumberTaken(' 2 ', pumps), isTrue);
    expect(pumpNumberTaken('2', pumps, exceptId: 'a'), isFalse);
    expect(pumpNumberTaken('9', pumps), isFalse);
  });

  test('payload and subtitle', () {
    final p = pumpPayload(id: null, number: ' 2 ', productId: 'p', productName: 'PMS', productUnit: 'L', productPrice: 700, model: ' M ', serial: '', manufacturer: 'Gilbarco', year: '2020');
    expect(p['pump_number'], '2');
    expect(p['id'], isNull);
    expect(p['model'], 'M');
    expect(p['product_price'], 700);
    expect(pumpSubtitle({'productName': 'PMS', 'manufacturer': 'Gilbarco', 'model': 'X'}), 'PMS · Gilbarco X');
    expect(pumpSubtitle({}), 'Fuel');
  });

  test('categories', () {
    expect(isDispensableCategory('Diesel'), isTrue);
    expect(isDispensableCategory('Bread'), isFalse);
  });
}

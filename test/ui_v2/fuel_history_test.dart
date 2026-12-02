import 'package:business_manager/features/fuel/history/fuel_history_data.dart';
import 'package:business_manager/features/fuel/widgets/fuel_kit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fuel sales are told apart from mini mart sales', () {
    expect(isFuelSaleMap({'category': 'Petrol'}), isTrue);
    expect(isFuelSaleMap({'saleType': 'pump'}), isTrue);
    expect(isFuelSaleMap({'items': [{'name': 'Diesel 20L'}]}), isTrue);
    expect(isFuelSaleMap({'items': [{'name': 'Bread', 'category': 'Food'}]}), isFalse);
    expect(isFuelSaleMap({}), isFalse);
  });

  test('stamps and litres', () {
    expect(fuelStamp(DateTime(2026, 11, 12, 15, 5)), '12 Nov, 3:05 PM');
    expect(fuelStamp(DateTime(2026, 1, 3, 0, 9)), '3 Jan, 12:09 AM');
    expect(fuelStamp(null), '');
    expect(fuelLitres(12.5), '12.500 L');
    expect(fuelDay(DateTime(2026, 12, 2)), '2 Dec 2026');
  });

  test('rows parse loose backend values', () {
    final s = pumpSaleLine({'id': 'a1', 'totalAmount': '1500.5', 'fuelVolume': 3, 'createdAt': 0}, (_) => 'B1');
    expect(s.amount, 1500.5);
    expect(s.litres, 3);
    expect(s.badges, 'B1');
    final m = martSaleLine({'id': 'x', 'total': 200, 'items': [1, 2]});
    expect(m.amount, 200);
    expect(m.items, 2);
    final u = uploadLine({'pumpNumber': 2, 'soldVolume': 10, 'digitalVolume': 11});
    expect(u.pump, '2');
    expect(u.digital, 11);
    expect(u.analog, isNull);
    expect(u.operator, 'N/A');
  });

  test('tile columns follow the width', () {
    expect(fuelColumns(320), 2);
    expect(fuelColumns(559), 2);
    expect(fuelColumns(560), 3);
    expect(fuelColumns(899), 3);
    expect(fuelColumns(900), 4);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/owner/owner_home_math.dart';

void main() {
  test('tileKey matches the old normalisation', () {
    expect(tileKey('Real_Estate'), 'realestate');
    expect(tileKey(' Auto Repair '), 'autorepair'.replaceAll(' ', ''));
    expect(tileKey(null), '');
  });
  test('daysLeft', () {
    final now = DateTime(2026, 12, 5);
    expect(daysLeft(null, now), isNull);
    expect(daysLeft(now.add(const Duration(days: 10, hours: 3)), now), 10);
    expect(daysLeft(now.subtract(const Duration(days: 3)), now), 0);
  });
  test('filterTiles', () {
    final tiles = [('Settings', 'Configure'), ('Customers', 'View & manage')];
    expect(filterTiles(tiles, '', (t) => t.$1, (t) => t.$2).length, 2);
    expect(filterTiles(tiles, 'cust', (t) => t.$1, (t) => t.$2).single.$1, 'Customers');
    expect(filterTiles(tiles, 'config', (t) => t.$1, (t) => t.$2).single.$1, 'Settings');
  });
  test('tileColumns and accentSlot', () {
    expect(tileColumns(360), 2);
    expect(tileColumns(700), 3);
    expect(tileColumns(1000), 4);
    expect(accentSlot('salon'), accentSlot(' Salon '));
    expect(accentSlot('hotel'), inInclusiveRange(0, 3));
  });
}

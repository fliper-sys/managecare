import 'package:business_manager/features/fuel/stock/fuel_stock_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fuel items are found by category, name or unit', () {
    expect(isFuelStockItem(category: 'Diesel', name: 'AGO', unit: 'L'), isTrue);
    expect(isFuelStockItem(category: 'x', name: 'Cooking gas 12kg', unit: 'cyl'), isTrue);
    expect(isFuelStockItem(category: 'Food', name: 'Bread', unit: 'pc'), isFalse);
  });

  test('stock updates add or set, and history gets the change', () {
    expect(nextFuelStock(current: 100, entered: 25, add: true), 125);
    expect(nextFuelStock(current: 100, entered: 25, add: false), 25);
    expect(fuelStockDelta(current: 100, entered: 25, add: true), 25);
    expect(fuelStockDelta(current: 100, entered: 25, add: false), -75);
  });

  test('totals value stock at cost', () {
    final t = fuelStockTotals([(stock: 100, cost: 600), (stock: 50, cost: 700)]);
    expect(t.products, 2);
    expect(t.stock, 150);
    expect(t.costValue, 95000);
    expect(fuelStockTotals(const []).products, 0);
  });

  test('blockers', () {
    expect(newFuelBlocker(name: '', price: 700, stock: 0), isNotNull);
    expect(newFuelBlocker(name: 'PMS', price: 0, stock: 0), isNotNull);
    expect(newFuelBlocker(name: 'PMS', price: 700, stock: -1), isNotNull);
    expect(newFuelBlocker(name: 'PMS', price: 700, stock: null), isNull);
    expect(fuelUpdateBlocker(quantity: null), isNotNull);
    expect(fuelUpdateBlocker(quantity: -1), isNotNull);
    expect(fuelUpdateBlocker(quantity: 0), isNull);
  });

  test('labels', () {
    expect(fuelActionLabel('add_stock'), 'Stock added');
    expect(fuelActionLabel('reconcile_count'), 'Reconcile count');
    expect(fuelActionLabel(''), 'Stock changed');
    expect(signedQty(12.5), '+12.50');
    expect(signedQty(-3), '-3.00');
    expect(fuelCategoryLabel('petrol'), 'Petrol');
  });
}

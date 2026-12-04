import 'package:business_manager/features/inventory/procurement/procurement_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('products map aliases and default category', () {
    final p = procurementProducts([{'id': '1', 'name': 'Rice', 'unit_price': 10, 'cost_price': 6, 'quantity': 3, 'category': ' '}]).single;
    expect((p['price'], p['cost'], p['category']), (10, 6, 'Uncategorized'));
  });

  test('categories sorted with All first; filter is case-insensitive', () {
    final ps = [
      {'name': 'a', 'category': 'Grains'},
      {'name': 'b', 'category': 'Drinks'},
    ];
    expect(procurementCategories(ps), ['All', 'Drinks', 'Grains']);
    expect(filterProcurement(ps, category: 'grains').length, 1);
    expect(filterProcurement(ps, category: 'All').length, 2);
  });

  test('pharmacy merge dedupes by name and prefixes ids', () {
    final out = mergePharmacy([{'id': '1', 'name': 'Panadol'}], [(id: '9', name: 'panadol', price: 1.0, stock: 1), (id: '8', name: 'Amoxil', price: 2.0, stock: 5)]);
    expect(out.length, 2);
    expect(out.last['id'], 'pharmacy_8');
  });

  test('batch items normalise units and strip pharmacy prefix', () {
    final l = defaultLine({'id': 'pharmacy_7', 'name': 'Flour', 'cost': 100, 'unit': 'kg'})
      ..quantity = 2
      ..unit = 'ton'
      ..cost = 1000000;
    final i = batchItems([l]).single;
    expect(i['productId'], '7');
    expect(i['quantity'], 2000);
    expect(i['unit'], 'kg');
    expect(i['cost'], 1000);
    expect(i['purchaseTotal'], 2000000);
    expect(batchTotalCost([i]), 2000000);
    expect(batchTotalQuantity([i]), 2);
  });

  test('owner email fallback order', () {
    expect(resolveOwnerEmail(profileEmail: 'a@x', businessEmail: 'b@x', userEmail: 'c@x', userIsOwner: true), 'a@x');
    expect(resolveOwnerEmail(businessEmail: 'b@x', userEmail: 'c@x', userIsOwner: true), 'b@x');
    expect(resolveOwnerEmail(userEmail: 'c@x', userIsOwner: true), 'c@x');
    expect(resolveOwnerEmail(userEmail: 'c@x', userIsOwner: false), '');
  });

  test('worker roles', () {
    expect(isBakerWorker({'role': 'Pastry chef'}), isTrue);
    expect(isBakerWorker({'roles': ['Baker']}), isTrue);
    expect(isSalesRepWorker({'role': 'sales'}), isTrue);
    expect(isSalesRepWorker({'role': 'cashier'}), isFalse);
  });

  test('unit notes', () {
    expect(unitNotes(selected: 'ton', base: 'kg').tonToKg, isTrue);
    expect(unitNotes(selected: 'kg', base: 'kg').convertCost, isFalse);
  });
}

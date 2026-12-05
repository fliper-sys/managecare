import 'package:business_manager/features/inventory/inventory_list_math.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(String id, String name,
        {num q = 20,
        num? min,
        num price = 100,
        String cat = 'Food',
        String sku = '',
        String barcode = '',
        Object? ing}) =>
    {
      'id': id,
      'name': name,
      'quantity': q,
      if (min != null) 'min_stock_level': min,
      'unit_price': price,
      'category': cat,
      'sku': sku,
      'barcode': barcode,
      if (ing != null) 'isIngredient': ing,
    };

void main() {
  final items = [
    invItem(row('1', 'Bread', q: 0, sku: 'BR-1')),
    invItem(row('2', 'Milk', q: 5)),
    invItem(row('3', 'Rice', q: 50, price: 900, barcode: '123')),
    invItem(row('4', 'Flour', q: 30, cat: 'Ingredient')),
    invItem(row('5', 'Salt', q: 8, min: 8, ing: 'true')),
  ];

  test('status uses zero as out and the item minimum as low', () {
    expect(invStatus(0, 10), InvStatus.out);
    expect(invStatus(10, 10), InvStatus.low);
    expect(invStatus(11, 10), InvStatus.ok);
    expect(invItem(row('x', 'n')).min, 10);
    expect(invItem({'quantity': '7'}).quantity, 7);
  });

  test('counts', () {
    final c = invCounts(items);
    expect((c.total, c.low, c.out), (5, 2, 1));
  });

  test('filters', () {
    expect(filterInv(items, status: InvStatus.out).map((e) => e.id), ['1']);
    expect(
        filterInv(items, status: InvStatus.low).map((e) => e.id), ['2', '5']);
    expect(
        filterInv(items, category: 'Ingredient').map((e) => e.id), ['4', '5']);
    expect(
        filterInv(items, category: 'Food').map((e) => e.id), ['1', '2', '3']);
    expect(filterInv(items, ingredientsOnly: true).length, 2);
    expect(filterInv(items, hideIngredients: true).length, 3);
    expect(filterInv(items, query: 'BR-1').map((e) => e.id), contains('1'));
    expect(filterInv(items, query: '123').map((e) => e.id), contains('3'));
  });

  test('sorting', () {
    expect(sortInv(items, InvSort.name).first.name, 'Bread');
    expect(sortInv(items, InvSort.price).first.name, 'Rice');
    expect(sortInv(items, InvSort.stock).first.name, 'Rice');
  });

  test('categories keep the base list and add new ones', () {
    final c = invCategories([invItem(row('9', 'x', cat: 'Tools')), ...items]);
    expect(c.first, 'All');
    expect(c.last, 'Tools');
    expect(c.where((e) => e == 'Food').length, 1);
  });

  test('bakery rules and quantities', () {
    expect(hidesIngredients(bakery: true, ingredientsOnly: false), isTrue);
    expect(hidesIngredients(bakery: true, ingredientsOnly: true), isFalse);
    expect(isBakeryType('BakeShop'), isTrue);
    expect(isBakeryType('retail'), isFalse);
    expect(invQty(12), '12');
    expect(invQty(2.5), '2.5');
    expect(invQty(0.25), '0.25');
  });

  test('export rows follow the filter', () {
    final shown = [items.first];
    expect(exportRows(all: items, shown: shown, filtered: true).length, 1);
    expect(exportRows(all: items, shown: shown, filtered: false).length, 5);
  });

  test('distributor validation order', () {
    expect(parseDistributor('150', '').error, contains('0% and 100%'));
    expect(parseDistributor('10', 'abc').error, contains('valid'));
    expect(parseDistributor('10', '-5').error, contains('negative'));
    final ok = parseDistributor('', '1,500');
    expect((ok.error, ok.discount, ok.price), (null, 0.0, 1500.0));
    expect(parseDistributor('10', '').price, isNull);
    final d = distributorOf(
        {'distributor_discount_percent': 5, 'distributorPrice': '250'});
    expect((d.discount, d.price), (5.0, 250.0));
  });
}

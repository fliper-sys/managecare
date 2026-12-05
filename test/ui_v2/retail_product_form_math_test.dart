import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/stock/product_form_math.dart';

void main() {
  test('requires name, price and stock', () {
    final e = validateProduct(name: ' ', price: '', stock: '');
    expect(e.keys, containsAll(['name', 'price', 'stock']));
    expect(validateProduct(name: 'Rice', price: '1,200.50', stock: '10'), isEmpty);
  });

  test('rejects bad and negative numbers', () {
    expect(validateProduct(name: 'a', price: 'abc', stock: '1')['price'], isNotNull);
    expect(validateProduct(name: 'a', price: '-1', stock: '1')['price'], isNotNull);
    expect(validateProduct(name: 'a', price: '1', stock: '-2')['stock'], isNotNull);
  });

  test('optional numbers only checked when filled', () {
    expect(validateProduct(name: 'a', price: '1', stock: '1', cost: '', wholesale: ''), isEmpty);
    expect(validateProduct(name: 'a', price: '1', stock: '1', cost: 'x')['cost'], isNotNull);
    expect(validateProduct(name: 'a', price: '1', stock: '1', discount: '101')['discount'], isNotNull);
    expect(validateProduct(name: 'a', price: '1', stock: '1', discount: '10'), isEmpty);
    expect(validateProduct(name: 'a', price: '1', stock: '1', multiplier: '0')['multiplier'], isNotNull);
  });

  test('retail needs a store', () {
    expect(validateProduct(name: 'a', price: '1', stock: '1', storeRequired: true, storeChosen: false)['store'], isNotNull);
    expect(validateProduct(name: 'a', price: '1', stock: '1', storeRequired: true, storeChosen: true), isEmpty);
  });

  test('business type rules', () {
    expect(requiresStore('Retail'), true);
    expect(requiresStore('mini-mart'), true);
    expect(requiresStore('bakery'), false);
    expect(isBakeryType('Bake Shop'), true);
    expect(isBakeryType('retail'), false);
  });

  test('bakeryFill sets unit, expiry and batch', () {
    final now = DateTime(2026, 12, 5);
    final f = bakeryFill('Bread', now, '');
    expect(f.unit, 'pcs');
    expect(f.expiry, DateTime(2026, 12, 7));
    expect(f.batch, 'Bread 5/12');
    expect(bakeryFill('Ingredient', now, 'Keep').batch, 'Keep');
    expect(bakeryFill('Ingredient', now, '').unit, 'kg');
  });
}

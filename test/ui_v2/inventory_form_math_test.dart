import 'package:business_manager/features/inventory/inventory_form_math.dart';
import 'package:flutter_test/flutter_test.dart';

NewProduct np({String category = 'Food', String unit = 'pcs', bool bakery = false, String price = '1,500', String qty = '12', String emoji = '', String? image}) => NewProduct(
      businessId: 'b', name: ' Rice ', sku: '', barcode: '', description: '', category: category, price: price, cost: '', quantity: qty, unit: unit, minStock: '', expiry: null, trackExpiry: false, emoji: emoji, bagWeight: '50', bakery: bakery, batchStamp: 7, imageUrl: image,
    );

void main() {
  test('shelf life and bakery defaults', () {
    expect(bakeryShelfLifeDays('Bread'), 2);
    expect(bakeryShelfLifeDays('Cake'), 3);
    expect(bakeryShelfLifeDays('Packaging'), 365);
    expect(bakeryShelfLifeDays('Fuel'), isNull);
    final now = DateTime(2026, 1, 1);
    final i = bakeryDefaults('Ingredient', now);
    expect((i.unit, i.trackExpiry, i.emoji), ('kg', true, 'flour'));
    expect(i.expiry, DateTime(2026, 4, 1));
    expect(bakeryDefaults('Packaging', now).trackExpiry, isFalse);
    expect(bakeryDefaults('Other', now).expiry, DateTime(2026, 1, 8));
  });

  test('add payload mirrors the old body', () {
    final m = addPayload(np());
    expect(m['name'], 'Rice');
    expect(m['price'], 1500.0);
    expect(m['quantity'], 12);
    expect(m['minStockLevel'], 10);
    expect(m.containsKey('storeId'), isFalse);
    final meta = m['metadata'] as Map;
    expect(meta['emoji'], '📦');
    expect(meta.containsKey('bagWeightKg'), isFalse);
    expect(meta.containsKey('businessSection'), isFalse);
  });

  test('add payload: ingredient, bag, bakery, decimals, image', () {
    final ing = addPayload(np(category: 'Ingredient', unit: 'bag', bakery: true, qty: '2.5', image: 'u'));
    expect(ing['price'], 0.0);
    expect(ing['quantity'], 2.5);
    final meta = ing['metadata'] as Map;
    expect(meta['isIngredient'], true);
    expect(meta['bagWeightKg'], 50.0);
    expect(meta['businessSection'], 'bakery');
    expect(meta['shelfLifeDays'], 90);
    expect(meta['batchLabel'], 'Ingredient_7');
    expect(meta['imageUrl'], 'u');
    expect(quantityValue('abc'), 0);
  });

  EditedProduct ep({String? saleUnit}) => EditedProduct(businessId: 'b', name: ' A ', sku: 'S', category: 'Food', quantity: '4.5', minStock: '', reorderLevel: '3', price: '100', cost: '', unit: 'kg', barcode: '', expiry: null, wholesale: '', saleUnit: saleUnit, multiplier: '', bagWeight: '', imageUrl: '', emoji: '', batchLabel: '', trackExpiry: true);

  test('edit payload falls back like the old form', () {
    final m = editPayload(ep());
    expect(m['name'], 'A');
    expect(m['quantity'], 4.5);
    expect(m['minStockLevel'], 3);
    expect(m['cost'], 0.0);
    final meta = m['metadata'] as Map;
    expect(meta['saleUnit'], 'kg');
    expect(meta['saleUnitMultiplier'], 1.0);
    expect(meta['trackExpiry'], true);
    expect((editPayload(ep(saleUnit: 'bag'))['metadata'] as Map)['saleUnit'], 'bag');
  });

  test('diff keeps the old rules', () {
    final c = diffChanges({'name': 'A', 'cost': null, 'quantity': 4}, {'name': 'B', 'cost': 2.0, 'quantity': 4.0, 'sku': null});
    expect(c.keys.toSet(), {'name', 'cost', 'quantity'});
    expect(diffChanges(null, {'a': 1}), isEmpty);
  });

  test('validators', () {
    expect(requiredText(' ', 'x'), 'x');
    expect(requiredAmount(''), 'Required');
    expect(requiredAmount('-1'), isNotNull);
    expect(requiredAmount('1,000'), isNull);
    expect(optionalAmount(''), isNull);
    expect(optionalAmount('x'), isNotNull);
    expect(requiredNumber('', 'need'), 'need');
    expect(requiredNumber('a', 'need'), contains('valid'));
    expect(optionalNumber('2'), isNull);
    expect(multiplierError('0'), isNotNull);
    expect(multiplierError('12'), isNull);
    expect(expiryLabel(DateTime(2027, 1, 5)), '5 Jan 2027');
    expect(expiryLabel(null), 'Select expiry date');
  });
}

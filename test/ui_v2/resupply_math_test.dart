import 'package:business_manager/features/inventory/bakery/resupply_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ingredient detection and search', () {
    expect(isIngredientItem({'isIngredient': 'true'}), isTrue);
    expect(isIngredientItem({'category': 'Dry Ingredients'}), isTrue);
    expect(isIngredientItem({'category': 'Bread'}), isFalse);
    final all = [{'name': 'Flour', 'sku': 'F1'}, {'name': 'Sugar', 'sku': 'S9'}];
    expect(searchIngredients(all, 's9').length, 1);
    expect(searchIngredients(all, '').length, 2);
  });

  test('add checks count what is already in the cart', () {
    expect(checkAdd(available: 10, inCart: 0, quantity: 0), AddCheck.invalid);
    expect(checkAdd(available: 10, inCart: 0, quantity: 10), AddCheck.ok);
    expect(checkAdd(available: 10, inCart: 6, quantity: 5), AddCheck.exceeds);
  });

  test('cart merges the same item', () {
    final cart = <String, CartLine>{};
    final flour = {'id': 'f', 'name': 'Flour', 'quantity': 20};
    addToCart(cart, flour, 2);
    addToCart(cart, flour, 3);
    addToCart(cart, {'name': 'No id'}, 1);
    expect(cart.length, 1);
    expect(inCart(cart, flour), 5);
    expect(resupplyItems(cart.values), [{'inventoryId': 'f', 'quantity': 5.0}]);
    expect(availableOf({'stock': 4}), 4);
  });

  test('bakers and dates', () {
    expect(bakeryWorkers([{'role': 'Baker'}, {'role': 'Pastry chef'}, {'role': 'cashier'}]).length, 2);
    expect(assignmentDate('2026-03-04T10:00:00'), '4/3/2026');
    expect(assignmentDate(null), 'Unknown');
  });
}

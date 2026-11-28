import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/pos/invoice_builder.dart';
import 'package:business_manager/templates/catalogue_cart/cart_models.dart';

void main() {
  const rice = CatalogueItem(id: 'r', name: 'Rice', price: 1000, stock: 50, unit: 'kg');
  const noodles = CatalogueItem(
    id: 'n', name: 'Indomie', price: 200, stock: 500, unit: 'pc',
    wholesalePrice: 2200, wholesaleUnit: 'carton', wholesaleMultiplier: 12,
  );

  test('builds lines, totals, tax and discount from the cart', () {
    final cart = CartState()
      ..add(rice)
      ..add(rice)
      ..add(noodles);
    cart.setTaxPercent(7.5);
    cart.setDiscount(100);
    final d = InvoiceDraft.fromCart(cart, now: DateTime.fromMillisecondsSinceEpoch(1700000000000));
    expect(d.number, 'INV-1700000000000');
    expect(d.items.length, 2);
    expect(d.subtotal, 2200); // 2 x 1000 + 200
    expect(d.tax, closeTo(165, 1e-9));
    expect(d.discount, 100);
    expect(d.total, closeTo(2265, 1e-9));
    expect(d.taxPercent, 7.5);
  });

  test('keeps a typed price and labels wholesale lines with their unit', () {
    final cart = CartState()
      ..add(rice)
      ..setOverride('r', 900)
      ..add(noodles);
    cart.setMode(PriceMode.wholesale);
    final d = InvoiceDraft.fromCart(cart);
    final r = d.items.firstWhere((m) => m['productId'] == 'r');
    expect(r['unitPrice'], 900);
    final n = d.items.firstWhere((m) => m['productId'] == 'n');
    expect(n['name'], 'Indomie (carton)');
    expect(n['pricingMode'], 'wholesale');
    expect(n['unitPrice'], 2200);
    expect(n['saleUnitMultiplier'], 12);
    expect(n['productName'], 'Indomie');
  });

  test('empty cart gives an empty draft', () {
    final d = InvoiceDraft.fromCart(CartState());
    expect(d.items, isEmpty);
    expect(d.total, 0);
  });
}

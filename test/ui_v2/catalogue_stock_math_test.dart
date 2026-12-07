import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/templates/catalogue_cart/stock_math.dart';

void main() {
  test('remaining never goes below zero', () {
    expect(remainingStock(10, 3), 7);
    expect(remainingStock(10, 10), 0);
    expect(remainingStock(2, 5), 0);
    expect(remainingStock(2.5, 1), 1.5);
  });
  test('levels', () {
    expect(stockLevel(0), StockLevel.none);
    expect(stockLevel(9.5), StockLevel.low);
    expect(stockLevel(10), StockLevel.ok);
    expect(stockLevel(4, lowAt: 5), StockLevel.low);
  });
  test('labels', () {
    expect(stockLabel(12), '12 left');
    expect(stockLabel(2.5, unit: 'kg'), '2.5 kg left');
    expect(stockLabel(0), 'None left');
    expect(stockLabel(0, onHand: false), 'Sold out');
  });
  test('layout name and columns', () {
    expect(layoutFromName('grid'), CatalogueLayout.grid);
    expect(layoutFromName(null), CatalogueLayout.list);
    expect(layoutFromName('x'), CatalogueLayout.list);
    expect(gridColumns(300), 2);
    expect(gridColumns(520), 3);
    expect(gridColumns(2000), 5);
  });
}

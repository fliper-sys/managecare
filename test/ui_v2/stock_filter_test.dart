import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/stock/stock_filter.dart';

StockEntry e(String name, double stock, {String cat = 'Drinks', String? barcode}) =>
    StockEntry(id: name, name: name, category: cat, stock: stock, price: 100, barcode: barcode);

void main() {
  final items = [
    e('Coke', 40),
    e('Fanta', 4),
    e('Water', 0),
    e('Bread', 9.5, cat: 'Bakery'),
    e('Milk', 25, cat: '', barcode: '6001234'),
  ];

  test('zero stock is Out, not Low (old screen got this wrong)', () {
    expect(statusOf(0), StockStatus.out);
    expect(statusOf(-2), StockStatus.out);
    expect(statusOf(0.5), StockStatus.low);
    expect(statusOf(9.99), StockStatus.low);
    expect(statusOf(10), StockStatus.inStock);
  });

  test('counts', () {
    final c = countStock(items);
    expect((c.all, c.low, c.out), (5, 2, 1));
  });

  test('categories sorted, All first, blank becomes Uncategorised', () {
    expect(categoriesOf(items), ['All', 'Bakery', 'Drinks', 'Uncategorised']);
  });

  test('filters combine and sort by name', () {
    expect(filterStock(items).map((x) => x.name), ['Bread', 'Coke', 'Fanta', 'Milk', 'Water']);
    expect(filterStock(items, status: StockStatus.low).map((x) => x.name), ['Bread', 'Fanta']);
    expect(filterStock(items, category: 'Drinks', status: StockStatus.out).map((x) => x.name), ['Water']);
    expect(filterStock(items, category: 'Uncategorised').map((x) => x.name), ['Milk']);
  });

  test('search covers name, barcode and category, case-insensitively', () {
    expect(filterStock(items, query: 'coKe').map((x) => x.name), ['Coke']);
    expect(filterStock(items, query: '6001').map((x) => x.name), ['Milk']);
    expect(filterStock(items, query: 'bakery').map((x) => x.name), ['Bread']);
    expect(filterStock(items, query: 'zzz'), isEmpty);
  });

  test('quantity labels', () {
    expect(qtyLabel(12), '12');
    expect(qtyLabel(2.5), '2.5');
    expect(qtyLabel(0.25), '0.25');
  });
}

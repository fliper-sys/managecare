import 'package:business_manager/features/inventory/procurement/procurement_history_math.dart';
import 'package:business_manager/features/inventory/product_details_math.dart';
import 'package:flutter_test/flutter_test.dart';

const rice = ProductRef(id: 'abc-123', name: 'Rice', barcode: '999');

Map<String, dynamic> sale(String id, DateTime at, List items) => {'id': id, 'createdAt': at.toIso8601String(), 'items': items};

void main() {
  test('item matching by id, name, barcode and containment', () {
    expect(saleItemMatches({'productId': 'abc-123'}, rice), isTrue);
    expect(saleItemMatches({'name': 'RICE'}, rice), isTrue);
    expect(saleItemMatches({'barcode': '999'}, rice), isTrue);
    expect(saleItemMatches({'name': 'Rice (50kg)'}, rice), isTrue);
    expect(saleItemMatches({'name': 'Beans', 'productId': 'zzz'}, rice), isFalse);
    expect(saleItemMatches({}, rice), isFalse);
  });

  test('sales stats, range includes the end day', () {
    final s1 = sale('1', DateTime(2026, 1, 5, 18), [{'name': 'Rice', 'quantity': 2, 'total': 1000, 'cost': 600}, {'name': 'Beans', 'quantity': 1, 'total': 10}]);
    final s2 = sale('2', DateTime(2026, 1, 1), [{'name': 'Rice', 'qty': 1, 'unitPrice': 500, 'unitCost': 300}]);
    final all = productSales([s2, s1], rice);
    expect(all.first['id'], '1');
    final st = salesStats(all, rice, DateTimeRange2(DateTime(2026, 1, 5), DateTime(2026, 1, 5)));
    expect((st.units, st.revenue, st.cost, st.records), (2.0, 1000.0, 600.0, 1));
    expect(st.margin, 40);
    final both = salesStats(all, rice, null);
    expect((both.units, both.revenue, both.cost), (3.0, 1500.0, 900.0));
  });

  test('csv escapes quotes and keeps only the product', () {
    final s = sale('1', DateTime(2026, 1, 5), [{'name': 'Rice', 'quantity': 1, 'total': 5}, {'name': 'Beans', 'quantity': 1}]);
    expect(salesCsv([s], const ProductRef(id: 'x', name: 'Rice "A"')), contains('"Rice ""A"""'));
    expect(salesCsv([s], rice).split('\n').where((l) => l.isNotEmpty).length, 2);
    expect(csvFileName('Rice A/B'), 'Rice_A_B_sales_history.csv');
  });

  test('procurement lines and stats', () {
    final p1 = {'id': 'p1', 'status': 'pending', 'createdAt': '2026-01-02', 'items': [{'productId': 'abc-123', 'quantity': 5, 'total': 250}]};
    final p2 = {'id': 'p2', 'status': 'received', 'createdAt': '2026-01-03', 'items': [{'productId': 'abc-123', 'quantity': 2, 'cost': 10}, {'productId': 'other', 'quantity': 9, 'total': 9}]};
    final st = procurementStats([p1, p2], 'abc-123');
    expect((st.units, st.cost, st.pending), (7.0, 270.0, 1));
    expect(productProcurements([p1, p2], 'abc-123').first['id'], 'p2');
    expect(productProcurements([p1, p2], 'nope'), isEmpty);
  });

  test('levels and margin', () {
    expect(stockLevel(11), StockLevel.ok);
    expect(stockLevel(5), StockLevel.low);
    expect(stockLevel(0), StockLevel.out);
    expect(profitMargin(100, 60), 40);
    expect(profitMargin(0, 5), 0);
    expect(shortSaleId('abcdefghijkl'), 'ABCDEFGH');
  });
}

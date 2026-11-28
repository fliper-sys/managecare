import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/detail/sale_detail_data.dart';

void main() {
  final sale = {
    'id': 'abc12345678',
    'referenceId': 'R-77',
    'finalAmount': 2700,
    'discountAmount': 300,
    'taxAmount': 0,
    'returnAmount': 900,
    'returnedQuantities': {'a': 1},
    'status': 'partially_refunded',
    'paymentMethod': 'Mixed',
    'paymentBreakdown': {'cash': 1700, 'transfer': 1000, 'card': 0},
    'customerName': 'Ada',
    'workerName': 'Tunde',
    'storeId': 's1',
    'items': [
      {'productId': 'a', 'productName': 'Rice', 'quantity': 2, 'price': 1000, 'saleUnit': 'kg'},
      {'productId': 'b', 'name': 'Soap', 'quantity': 1, 'unit_price': 1000},
    ],
  };

  test('reads lines, totals and refund', () {
    final d = SaleDetail.fromMap(sale);
    expect(d.lines.length, 2);
    expect((d.lines[0].name, d.lines[0].quantity, d.lines[0].total, d.lines[0].returned, d.lines[0].unit), ('Rice', 2.0, 2000.0, 1.0, 'kg'));
    expect((d.lines[1].name, d.lines[1].unitPrice, d.lines[1].returned), ('Soap', 1000.0, 0.0));
    expect(d.subtotal, 3000);
    expect((d.discount, d.tax, d.paid, d.refunded, d.net), (300.0, 0.0, 2700.0, 900.0, 1800.0));
    expect(d.hasRefund, true);
    expect(d.isFullyRefunded, false);
    expect(d.reference, 'R-77');
  });

  test('split payment parts skip zero amounts and are title-cased', () {
    final d = SaleDetail.fromMap(sale);
    expect(d.payments.map((p) => (p.method, p.amount)), [('Cash', 1700.0), ('Transfer', 1000.0)]);
  });

  test('people and store', () {
    final d = SaleDetail.fromMap(sale);
    expect((d.customer, d.soldBy, d.storeId), ('Ada', 'Tunde', 's1'));
  });

  test('snake_case rows and missing fields get safe defaults', () {
    final d = SaleDetail.fromMap({
      'id': 'x1',
      'final_amount': 500,
      'items': [
        {'product_name': 'Pen', 'qty': 5, 'unit_price': 100}
      ],
    });
    expect((d.customer, d.paymentMethod, d.status, d.soldBy), ('Walk-in Customer', 'Cash', 'completed', null));
    expect((d.lines.single.name, d.lines.single.total, d.paid, d.refunded, d.net), ('Pen', 500.0, 500.0, 0.0, 500.0));
    expect(d.reference, 'x1');
    expect(d.payments, isEmpty);
  });

  test('a sale with no items still shows its total as the subtotal', () {
    final d = SaleDetail.fromMap({'id': 'y', 'finalAmount': 900});
    expect(d.lines, isEmpty);
    expect(d.subtotal, 900);
  });
}

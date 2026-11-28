import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/refund/refund_math.dart';

Map<String, dynamic> sale({double final_ = 3000, double returned = 0, Map<String, dynamic>? rq}) => {
      'finalAmount': final_,
      'returnAmount': returned,
      'returnedQuantities': rq ?? {},
      'items': [
        {'productId': 'a', 'productName': 'Rice', 'quantity': 2, 'price': 1000},
        {'productId': 'b', 'name': 'Indomie (carton)', 'quantity': 1, 'unitPrice': 1000, 'saleUnitMultiplier': 12, 'saleUnit': 'carton'},
      ],
    };

void main() {
  test('lines carry remaining quantity, price and stock per unit', () {
    final l = refundLines(sale());
    expect(l.length, 2);
    expect((l[0].productId, l[0].remaining, l[0].unitPrice, l[0].stockPerUnit), ('a', 2, 1000.0, 1.0));
    expect((l[1].name, l[1].stockPerUnit, l[1].unitLabel), ('Indomie (carton)', 12.0, 'carton'));
  });

  test('already returned quantities reduce what is left, full lines drop out', () {
    final l = refundLines(sale(rq: {'a': 1, 'b': 1}));
    expect(l.length, 1);
    expect(l.single.remaining, 1);
  });

  test('stock to restore is in base units (a returned carton is 12)', () {
    final l = refundLines(sale());
    l[1].selected = 1;
    expect(l[1].stockToRestore, 12);
    l[0].selected = 2;
    expect(l[0].stockToRestore, 2);
  });

  test('no discount: refund is the line price times quantity', () {
    final s = sale();
    final l = refundLines(s);
    l[0].selected = 1;
    expect(paidRatio(s), 1);
    expect(refundAmount(s, l), 1000);
  });

  test('a discounted sale refunds what was paid, pro rata', () {
    final s = sale(final_: 2700); // 3000 of goods, 300 discount
    final l = refundLines(s);
    expect(paidRatio(s), closeTo(0.9, 1e-9));
    l[0].selected = 1;
    expect(refundAmount(s, l), 900);
  });

  test('tax raises the refund in the same proportion', () {
    final s = sale(final_: 3225); // 7.5% tax
    final l = refundLines(s);
    l[0].selected = 2;
    expect(refundAmount(s, l), 2150);
  });

  test('returning everything refunds exactly what is left, no stranded kobo', () {
    final s = sale(final_: 2999.99);
    final l = refundLines(s);
    l[0].selected = 2;
    l[1].selected = 1;
    expect(refundAmount(s, l), 2999.99);
  });

  test('later refund never exceeds what is left', () {
    final s = sale(final_: 3000, returned: 2500, rq: {'a': 2});
    expect(refundableLeft(s), 500);
    final l = refundLines(s); // only the carton line remains
    l.single.selected = 1;
    expect(refundAmount(s, l), 500); // would be 1000 by price, capped
  });

  test('snake_case fields from the server work', () {
    final s = {
      'final_amount': 1000,
      'return_amount': 0,
      'returned_quantities': {'x': 1},
      'items': [
        {'product_id': 'x', 'product_name': 'Soap', 'quantity': 3, 'unit_price': 500, 'sale_unit_multiplier': 1},
      ],
    };
    final l = refundLines(s);
    expect((l.single.productId, l.single.remaining, l.single.unitPrice), ('x', 2, 500.0));
    expect(paidRatio(s), closeTo(1000 / 1500, 1e-9));
  });

  test('problems are reported in plain words', () {
    final s = sale();
    final l = refundLines(s);
    expect(refundProblem(s, l, 'Defective'), 'Choose at least one item to return');
    l[0].selected = 1;
    expect(refundProblem(s, l, ''), 'Choose a reason');
    expect(refundProblem(s, l, 'Defective'), isNull);
    final done = sale(final_: 3000, returned: 3000);
    final l2 = refundLines(done);
    l2[0].selected = 1;
    expect(refundProblem(done, l2, 'Defective'), 'Nothing left to refund on this sale');
  });

  test('reason text', () {
    expect(reasonText('Defective', 'ignored'), 'Defective');
    expect(reasonText('Other', '  cracked  '), 'Other: cracked');
    expect(reasonText('Other', ''), 'Other');
  });
}

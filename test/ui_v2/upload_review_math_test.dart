import 'package:business_manager/features/fuel/review/upload_review_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sold volume follows cash taken over the price', () {
    expect(reviewSoldVolume({'productPrice': 700, 'shiftOpeningCash': 1000, 'shiftCloseCash': 8000}), 10);
    expect(reviewSoldVolume({'productPrice': 700, 'shiftOpeningCash': 9000, 'shiftCloseCash': 8000}), 0);
    expect(reviewSoldVolume({'productPrice': 0, 'soldVolume': 12.5}), 12.5);
  });

  test('start values read loose backend numbers', () {
    final v = reviewStartValues({'openingVolume': '1,200.5', 'closingVolume': 1000, 'posAmount': null, 'productPrice': 0, 'soldVolume': 3});
    expect(v['opening_volume'], 1200.5);
    expect(v['closing_volume'], 1000);
    expect(v['pos_amount'], 0);
    expect(v['sold_volume'], 3);
    expect(v.keys.length, reviewFields.length);
  });

  test('cash lines drop empty denominations and total up', () {
    final lines = cashLinesFrom([
      {'denomination': 500, 'pieces': 4},
      {'denomination': 0, 'pieces': 9},
      {'denomination': '1000', 'pieces': '2'},
    ]);
    expect(lines.length, 2);
    expect(cashLinesTotal(lines), 4000);
    expect(cashLinesFrom(null), isEmpty);
  });

  test('approval body carries edited values and recomputed amounts', () {
    final body = approvalUpdates(values: {'cash_amount': 100}, lines: const [CashLine(denomination: 200, pieces: 3)]);
    expect(body['cash_amount'], 100);
    expect((body['cash_breakdown'] as List).single, {'denomination': 200.0, 'pieces': 3, 'amount': 600.0});
  });

  test('result text', () {
    expect(reviewResultText('approve'), 'Pump upload approved');
    expect(reviewResultText('faulty'), 'Pump upload marked faulty');
    expect(adjustmentLine({'field': 'cash', 'oldValue': 1, 'newValue': 2}), 'cash: 1 -> 2');
  });
}

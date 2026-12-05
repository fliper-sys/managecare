import 'package:business_manager/features/fuel/badge/badge_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('numbers and rows', () {
    expect(badgeNumber('1,200.5'), 1200.5);
    expect(badgeNumber(null), 0);
    expect(badgeRows([{'a': 1}, 'x']).length, 1);
    expect(badgeRows(null), isEmpty);
  });

  test('badge ids and labels fall back through the old keys', () {
    expect(badgeId({'badge_id': 'b1'}), 'b1');
    expect(badgeLabelNumber({'id': 'b1', 'badgeCode': 'P-7'}), 'P-7');
    expect(badgeLabelNumber({'id': 'b1'}), 'b1');
  });

  test('reconciliation variance defaults to actual minus expected', () {
    final r = reconRow({'productName': 'PMS', 'expectedQuantity': 100, 'actual_quantity': 90});
    expect((r.name, r.expected, r.actual, r.variance), ('PMS', 100.0, 90.0, -10.0));
    expect(reconRow({'variance': 5, 'expected': 1, 'actual': 2}).variance, 5);
    expect(reconRow({}).name, 'Product');
  });

  test('payments and deposits', () {
    expect(paymentRow({'paymentMethod': 'Card', 'total': '5,000'}), (method: 'Card', amount: 5000.0));
    final d = depositRow({'bankName': 'GTB', 'depositDate': '2026-01-02', 'deposit_amount': 10});
    expect((d.bank, d.date, d.amount), ('GTB', '2026-01-02', 10.0));
  });

  test('sections', () {
    final a = accountability({'reconciliation': [{'x': 1}], 'expected_balance': 50, 'payments': [{'y': 1}], 'deposits': []});
    expect((a.products.length, a.expected, a.payments.length, a.deposits.length), (1, 50.0, 1, 0));
  });

  test('validation', () {
    expect(validDip(0), isTrue);
    expect(validDip(-1), isFalse);
    expect(validDip(null), isFalse);
    expect(validAllocation(0), isFalse);
    expect(validAllocation(2), isTrue);
  });
}

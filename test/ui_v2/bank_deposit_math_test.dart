import 'package:business_manager/features/fuel/deposits/bank_deposit_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only owners and managers use station cash', () {
    expect(canUseStationCash(role: 'fuel_manager', isOwner: false), isTrue);
    expect(canUseStationCash(role: 'cashier', isOwner: false), isFalse);
    expect(canUseStationCash(role: 'cashier', isOwner: true), isTrue);
    expect(canUseStationCash(role: 'pump_operator', isOwner: false), isFalse);
  });

  test('date and time text are zero padded', () {
    expect(depositDateText(DateTime(2026, 1, 5)), '2026-01-05');
    expect(depositTimeText(9, 5), '09:05');
  });

  test('blockers', () {
    expect(depositBlocker(depositor: 'Ada', bank: 'GTB', amount: 5000), isNull);
    expect(depositBlocker(depositor: ' ', bank: 'GTB', amount: 5000), isNotNull);
    expect(depositBlocker(depositor: 'Ada', bank: '', amount: 5000), isNotNull);
    expect(depositBlocker(depositor: 'Ada', bank: 'GTB', amount: 0), isNotNull);
  });

  test('body matches the backend fields', () {
    final b = depositBody(
      depositor: ' Ada ',
      date: DateTime(2026, 12, 2),
      hour: 14,
      minute: 30,
      amount: 250000,
      bank: 'GTB',
      accountNumber: '0123456789',
      accountName: 'Jos Fuels',
      receiptUrl: null,
      recordedBy: 'u1',
      recordedByName: 'Bari',
    );
    expect(b['depositor_name'], 'Ada');
    expect(b['deposit_date'], '2026-12-02');
    expect(b['deposit_time'], '14:30');
    expect(b['amount'], 250000);
    expect(b['deposited_cash_entry'], 250000);
    expect(b['receipt_url'], isNull);
  });

  test('rows and totals', () {
    final l = depositLine({'amount': '1,500', 'bank_name': 'GTB', 'deposit_date': '2026-12-01', 'deposit_time': '10:00', 'balance_cash_at_hand': 200, 'receipt_url': 'x'});
    expect(l.amount, 1500);
    expect(l.when, '2026-12-01 10:00');
    expect(l.hasReceipt, isTrue);
    expect(depositsTotal([l, l]), 3000);
  });
}

import 'package:business_manager/features/retail/credit/credit_math.dart';
import 'package:flutter_test/flutter_test.dart';

LedgerEntry e(String id, LedgerType t, double a, DateTime at, {DateTime? due}) =>
    LedgerEntry(id: id, type: t, amount: a, at: at, dueDate: due);

void main() {
  final now = DateTime(2026, 11, 29);

  test('payments clear the oldest charge first', () {
    final acc = CreditAccount.fromEntries([
      e('1', LedgerType.charge, 1000, DateTime(2026, 10, 1)),
      e('2', LedgerType.charge, 500, DateTime(2026, 11, 1)),
      e('3', LedgerType.payment, 1200, DateTime(2026, 11, 5)),
    ]);
    expect(acc.balance, 300);
    expect(acc.open.length, 1);
    expect(acc.open.first.entry.id, '2');
    expect(acc.open.first.remaining, 300);
  });

  test('write-off clears debt like a payment', () {
    final acc = CreditAccount.fromEntries([
      e('1', LedgerType.charge, 800, DateTime(2026, 9, 1)),
      e('2', LedgerType.writeOff, 800, DateTime(2026, 11, 1)),
    ]);
    expect(acc.balance, 0);
    expect(acc.open, isEmpty);
  });

  test('ageing uses due date, else sale day', () {
    final acc = CreditAccount.fromEntries([
      e('1', LedgerType.charge, 100, DateTime(2026, 8, 1)), // 120 days late
      e('2', LedgerType.charge, 200, DateTime(2026, 10, 20), due: DateTime(2026, 11, 10)), // 19 late
      e('3', LedgerType.charge, 300, DateTime(2026, 11, 20), due: DateTime(2026, 12, 20)), // not due
    ]);
    final a = acc.ageing(now);
    expect(a[AgeBucket.over60], 100);
    expect(a[AgeBucket.d1to30], 200);
    expect(a[AgeBucket.current], 300);
    expect(acc.overdue(now), 300);
  });

  test('bucket edges', () {
    expect(bucketFor(0), AgeBucket.current);
    expect(bucketFor(1), AgeBucket.d1to30);
    expect(bucketFor(30), AgeBucket.d1to30);
    expect(bucketFor(31), AgeBucket.d31to60);
    expect(bucketFor(61), AgeBucket.over60);
  });

  test('credit room and problems', () {
    expect(creditRoom(limit: 5000, balance: 3000), 2000);
    expect(creditRoom(limit: 5000, balance: 6000), 0);
    expect(creditProblem(hasCustomer: false, amount: 10, room: 0, limit: 0), isNotNull);
    expect(creditProblem(hasCustomer: true, amount: 10, room: 0, limit: 0), isNotNull);
    expect(creditProblem(hasCustomer: true, amount: 3000, room: 2000, limit: 5000), isNotNull);
    expect(creditProblem(hasCustomer: true, amount: 2000, room: 2000, limit: 5000), isNull);
    expect(creditProblem(hasCustomer: false, amount: 0, room: 0, limit: 0), isNull);
  });

  test('deposit split is clamped', () {
    expect(creditSplit(total: 1000, deposit: 300).onCredit, 700);
    expect(creditSplit(total: 1000, deposit: 1500).onCredit, 0);
    expect(creditSplit(total: 1000, deposit: -5).paidNow, 0);
  });

  test('repayment problems', () {
    expect(repaymentProblem(amount: 0, owed: 100), isNotNull);
    expect(repaymentProblem(amount: 101, owed: 100), isNotNull);
    expect(repaymentProblem(amount: 100, owed: 100), isNull);
  });

  test('fromMap reads server rows', () {
    final x = LedgerEntry.fromMap({'id': 'a', 'entry_type': 'write_off', 'amount': '12.50', 'created_at': '2026-11-01T10:00:00Z', 'due_date': '2026-11-20'});
    expect(x.type, LedgerType.writeOff);
    expect(x.amount, 12.5);
    expect(x.dueDate, DateTime(2026, 11, 20));
  });
}

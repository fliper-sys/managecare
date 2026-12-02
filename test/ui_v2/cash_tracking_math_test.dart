import 'package:business_manager/features/fuel/cash/cash_tracking_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only owners and admins correct totals', () {
    expect(canCorrectCashTotals(role: 'admin', isOwner: false), isTrue);
    expect(canCorrectCashTotals(role: 'manager', isOwner: false), isFalse);
    expect(canCorrectCashTotals(role: 'fuel_manager', isOwner: false), isFalse);
    expect(canCorrectCashTotals(role: 'cashier', isOwner: true), isTrue);
  });

  test('correction body reads typed amounts with commas', () {
    final b = correctionBody(values: {'cash_income': '1,250.50', 'pos_income': '0'}, note: ' recount ', userId: 'u', userName: 'Bari');
    expect(b['cash_income'], 1250.5);
    expect(b['pos_income'], 0);
    expect(b['balance_cash_at_hand'], 0);
    expect(b['note'], 'recount');
    expect(b.keys.length, cashTotalFields.length + 3);
  });

  test('admin submission', () {
    expect(adminSubmissionBlocker(receiver: '', amount: 5), isNotNull);
    expect(adminSubmissionBlocker(receiver: 'Ada', amount: 0), isNotNull);
    expect(adminSubmissionBlocker(receiver: 'Ada', amount: 5), isNull);
    expect(adminSubmissionBody(receiver: ' Ada ', amount: 5, note: ' x ', userId: 'u', userName: 'n')['receiver_name'], 'Ada');
  });

  test('csv escapes quotes and keeps all three sections', () {
    final csv = cashReportCsv(
      income: [{'worker_name': 'A "Big" B', 'total_amount': 10}],
      deposits: [{'amount': 5, 'bank_name': 'GTB', 'deposit_date': '2026-12-01', 'deposit_time': '10:00'}],
      admin: [{'amount': 2, 'receiver_name': 'Ada'}],
    );
    final lines = csv.split('\n');
    expect(lines.length, 4);
    expect(lines[0].startsWith('"Type","Date"'), isTrue);
    expect(lines[1].contains('"A ""Big"" B"'), isTrue);
    expect(lines[2].startsWith('"Bank Deposit","2026-12-01 10:00"'), isTrue);
    expect(lines[3].startsWith('"Admin Submission"'), isTrue);
  });
}

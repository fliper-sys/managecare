import 'package:business_manager/features/fuel/uploads/upload_history_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pump options merge, dedupe and sort numerically', () {
    final o = pumpOptions(
      pumps: [
        {'id': 'b', 'pumpNumber': '10', 'productName': 'PMS'},
        {'id': 'a', 'pumpNumber': '2', 'productName': 'AGO'},
      ],
      uploads: [
        {'pumpId': 'a', 'pumpNumber': '2'},
        {'pumpId': '', 'pumpNumber': '7', 'productName': 'DPK'},
        {'pumpId': '', 'pumpNumber': ''},
      ],
    );
    expect(o.map((e) => e.number), ['2', '7', '10']);
    expect(o[1].id, 'number:7');
    expect(o[0].label, 'Pump 2 · AGO');
  });

  test('pump matching', () {
    const byId = PumpOption(id: 'a', number: '2', product: '');
    expect(matchesPump({'pumpId': 'a'}, byId), isTrue);
    expect(matchesPump({'pumpId': 'z', 'pumpNumber': '2'}, byId), isTrue);
    expect(matchesPump({'pumpId': 'z', 'pumpNumber': '3'}, byId), isFalse);
    const byNum = PumpOption(id: 'number:7', number: '7', product: '');
    expect(matchesPump({'pumpNumber': '7'}, byNum), isTrue);
    expect(matchesPump({'pumpNumber': '8'}, byNum), isFalse);
    expect(matchesPump({'pumpNumber': '8'}, null), isTrue);
  });

  test('sold, expected and paid fall back in order', () {
    expect(historySoldVolume({'soldVolume': 5}), 5);
    expect(historySoldVolume({'cashDerivedVolume': 3}), 3);
    expect(historySoldVolume({'openingVolume': 10, 'closingVolume': 14.5}), 4.5);
    expect(historyExpected({'expectedAmount': 900}, 1), 900);
    expect(historyExpected({'shiftOpeningCash': 100, 'shiftCloseCash': 350.456}, 1), 250.46);
    expect(historyExpected({'productPrice': 700}, 2), 1400);
    expect(historyExpected({}, 0), 0);
    expect(historyTotalPaid({'totalPaid': 50}), 50);
    expect(historyTotalPaid({'cashAmount': 30, 'posAmount': 20}), 50);
  });

  test('breakdown summary', () {
    expect(historyBreakdown([{'denomination': 500, 'pieces': 4}, {'denomination': 100, 'count': 0}]), '₦500 x 4');
    expect(historyBreakdown({'200': 2, '50': {'pieces': 1.5}}), '₦200 x 2, ₦50 x 1.50');
    expect(historyBreakdown(null), '');
  });

  test('status, mismatch and visible rows', () {
    expect(historyStatusLabel('x'), 'Pending review');
    expect(historyStatusTone('faulty'), 'danger');
    expect(hasMismatch({'discrepancyNotes': ['a']}), isTrue);
    expect(hasMismatch({}), isFalse);
    final rows = visibleUploads([
      {'id': '1', 'uploadedAt': '2026-01-01', 'pumpId': 'a'},
      {'id': '2', 'uploadedAt': '2026-02-01', 'pumpId': 'a'},
      {'id': '3', 'uploadedAt': '2026-03-01', 'pumpId': 'a', 'isDisputed': true},
      {'id': '4', 'uploadedAt': '2026-04-01', 'pumpId': 'b'},
    ], const PumpOption(id: 'a', number: '1', product: ''));
    expect(rows.map((r) => r['id']), ['2', '1']);
  });

  test('validation rows keep the old order and signs', () {
    final rows = validationRows({
      'openingVolume': 100,
      'closingVolume': 150,
      'previousClosingVolume': 98,
      'previousShiftClosingCash': 1000,
      'shiftOpeningCash': 900,
      'shiftCloseCash': 1900,
      'soldVolume': 50,
      'expectedAmount': 1000,
      'cashAmount': 900,
      'posAmount': 100,
      'analogOpeningVolume': 10,
      'previousAnalogClosingVolume': 10,
      'analogClosingVolume': 60,
    });
    expect(rows.first.value, 2);
    expect(rows[1].value, 100);
    expect(rows[2].value, 1000);
    expect(rows.length, 8);
    expect(rows.firstWhere((x) => x.label.startsWith('Expected')).value, 0);
    expect(validationRows({}).length, 4);
  });
}

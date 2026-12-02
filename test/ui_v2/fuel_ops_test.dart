import 'package:business_manager/features/fuel/fuel_home_data.dart';
import 'package:business_manager/features/fuel/fuel_ops.dart';
import 'package:flutter_test/flutter_test.dart';

FuelAccess acc(String role, {bool petroleum = true, bool owner = false, List<String> perms = const []}) =>
    FuelAccess.from(petroleum: petroleum, isOwner: owner, role: role, permissions: perms);

List<FuelOpId> ids(FuelAccess a, {int p = 0, int d = 0}) => fuelOperations(a, pendingReview: p, declined: d).map((o) => o.id).toList();

void main() {
  test('owner at a petrol station sees every tool', () {
    final r = ids(acc('owner', owner: true));
    expect(r, containsAll([FuelOpId.pumpSale, FuelOpId.uploadReview, FuelOpId.bankDeposits, FuelOpId.cashTracking, FuelOpId.pumpConfig, FuelOpId.history]));
    expect(r.length, 15);
  });

  test('gas plant has no upload review, status, deposits or cash tracking', () {
    final r = ids(acc('owner', petroleum: false, owner: true));
    expect(r, isNot(contains(FuelOpId.uploadReview)));
    expect(r, isNot(contains(FuelOpId.uploadStatus)));
    expect(r, isNot(contains(FuelOpId.bankDeposits)));
    expect(r, isNot(contains(FuelOpId.cashTracking)));
    expect(r, contains(FuelOpId.pumpSale));
  });

  test('pump operator sees pump tools and upload status only', () {
    final r = ids(acc('pump_operator'));
    expect(r, containsAll([FuelOpId.pumpSale, FuelOpId.upload, FuelOpId.uploadHistory, FuelOpId.uploadStatus]));
    expect(r, isNot(contains(FuelOpId.uploadReview)));
    expect(r, isNot(contains(FuelOpId.shopPos)));
    expect(r, isNot(contains(FuelOpId.bankDeposits)));
  });

  test('shop cashier at a petrol station sees the shop and history only', () {
    final r = ids(acc('cashier'));
    expect(r, containsAll([FuelOpId.shopPos, FuelOpId.history]));
    expect(r, isNot(contains(FuelOpId.pumpSale)));
  });

  test('badges: pending review for managers, declined for operators', () {
    final mgr = fuelOperations(acc('manager'), pendingReview: 3, declined: 2);
    expect(mgr.firstWhere((o) => o.id == FuelOpId.uploadReview).badge, 3);
    expect(mgr.firstWhere((o) => o.id == FuelOpId.uploadHistory).badge, isNull);
    final op = fuelOperations(acc('pump_operator'), declined: 2);
    expect(op.firstWhere((o) => o.id == FuelOpId.uploadHistory).badge, 2);
    expect(fuelOperations(acc('manager')).firstWhere((o) => o.id == FuelOpId.uploadReview).badge, isNull);
  });

  test('routes differ by station type', () {
    final p = fuelOperations(acc('owner', owner: true)).firstWhere((o) => o.id == FuelOpId.pumpSale).route;
    final g = fuelOperations(acc('owner', petroleum: false, owner: true)).firstWhere((o) => o.id == FuelOpId.pumpSale).route;
    expect(p, isNot(g));
    expect(fuelOperations(acc('owner', owner: true)).firstWhere((o) => o.id == FuelOpId.support).route, isNull);
  });

  test('litres label trims zeros', () {
    expect(litresLabel(12), '12 L');
    expect(litresLabel(12.5), '12.5 L');
    expect(litresLabel(12.256), '12.26 L');
    expect(litresLabel(0), '0 L');
  });

  test('sale row parsing', () {
    final r = fuelSaleRowFrom({'id': 'abcdefghi', 'createdAt': '2026-12-01T10:30:00', 'totalAmount': '1500', 'fuelVolume': 3});
    expect(r.ref, 'abcdef');
    expect(r.amount, 1500);
    expect(r.litres, 3);
    expect(r.at, DateTime(2026, 12, 1, 10, 30));
    expect(shortSaleRef(null), 'PENDING');
    expect(fuelSaleRowFrom({}).at, isNull);
  });
}

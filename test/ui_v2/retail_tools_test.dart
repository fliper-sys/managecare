import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/core/constants/routes.dart';
import 'package:business_manager/features/retail/home/retail_tools.dart';

Iterable<RetailTool> _all(bool bakery) => retailToolGroups(bakery: bakery).expand((g) => g.tools);

void main() {
  accessTests();
  test('retail has procurement, suppliers, stores, expenses and no bakery tools', () {
    final routes = _all(false).map((t) => t.route).toSet();
    expect(routes, containsAll([Routes.procurement, Routes.retailSuppliers, Routes.retailStores, Routes.expenseReport, Routes.lowStockProducts, Routes.expiryTracker]));
    expect(routes.contains(Routes.bakeryResupply), isFalse);
    expect(routes.contains(Routes.bakeryProcurements), isFalse);
  });
  test('bakery adds resupply, bakery procurements, baker performance, distributor sales', () {
    final routes = _all(true).map((t) => t.route).toSet();
    expect(routes, containsAll([Routes.bakeryResupply, Routes.bakeryProcurements, Routes.bakeryBakerPerformanceReport, Routes.distributorSalesReport, Routes.procurementHistory]));
    expect(_all(true).any((t) => t.label == 'Freshness tracker'), isTrue);
  });
  test('ids are unique and only support has no route', () {
    for (final b in [false, true]) {
      final ids = _all(b).map((t) => t.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(_all(b).where((t) => t.route == null).map((t) => t.id), ['support']);
    }
  });
  test('filter keeps matching tools only', () {
    final g = filterRetailTools(retailToolGroups(bakery: false), 'stock');
    expect(g.expand((x) => x.tools).map((t) => t.id), contains('low_stock'));
    expect(filterRetailTools(retailToolGroups(bakery: false), 'zzz'), isEmpty);
    expect(filterRetailTools(retailToolGroups(bakery: false), ' ').length, 5);
  });
}

void accessTests() {
  group('RetailAccess', () {
    RetailAccess who(String role, {bool owner = false, List<String> perms = const []}) =>
        RetailAccess.from(isOwner: owner, role: role, permissions: perms);
    final ids = retailToolGroups(bakery: true).expand((g) => g.tools).map((t) => t.id).toList();

    test('owner and manager open everything', () {
      for (final w in [who('owner', owner: true), who('manager')]) {
        expect(ids.every(w.allows), isTrue);
      }
    });
    test('a worker with a custom permission list only gets what it names', () {
      final w = who('cashier', perms: ['sales']);
      expect(w.allows('pos'), isTrue);
      expect(w.allows('procurement'), isFalse);
      expect(w.allows('reports'), isFalse);
      expect(w.allows('stores'), isFalse);
      expect(w.allows('printer'), isFalse);
      expect(w.allows('workers'), isFalse);
      expect(w.allows('refunds'), isFalse);
      expect(w.allows('support'), isTrue);
    });
    test('procurement and expenses follow their screen permissions', () {
      final w = who('staff', perms: ['access_procurement_screen', 'access_expenses_screen']);
      expect(w.allows('procurement'), isTrue);
      expect(w.allows('suppliers'), isTrue);
      expect(w.allows('expenses'), isTrue);
      expect(w.allows('inventory'), isFalse);
    });
    test('stores and printer settings are for full-access roles only', () {
      expect(who('staff', perms: ['manage_inventory', 'view_reports']).allows('stores'), isFalse);
      expect(who('admin').allows('stores'), isTrue);
    });
  });
}

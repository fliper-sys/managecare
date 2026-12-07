import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/core/constants/routes.dart';
import 'package:business_manager/features/retail/home/retail_tools.dart';

Iterable<RetailTool> _all(bool bakery) => retailToolGroups(bakery: bakery).expand((g) => g.tools);

void main() {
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

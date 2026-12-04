import 'package:business_manager/features/inventory/procurement/procurement_history_math.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> p(String id, DateTime at, {double cost = 100, num qty = 2, String supplier = '', String baker = '', List items = const []}) =>
    {'id': id, 'createdAt': at.toIso8601String(), 'totalCost': cost, 'totalQuantity': qty, 'supplierName': supplier, 'bakerName': baker, 'items': items};

void main() {
  final a = p('P1', DateTime(2026, 1, 5, 18), items: [{'name': 'Flour'}], supplier: 'Acme', baker: 'Ada');
  final b = p('P2', DateTime(2026, 1, 5, 9), cost: 50, qty: 1, items: [{'name': 'Sugar'}]);
  final c = p('P3', DateTime(2026, 1, 3), items: [{'name': 'Salt'}]);

  test('range includes the whole end day', () {
    final r = DateTimeRange2(DateTime(2026, 1, 5), DateTime(2026, 1, 5));
    expect(visibleProcurements([a, b, c], range: r).map((e) => e['id']), ['P1', 'P2']);
  });

  test('search by item name or id; bakery search by supplier or baker', () {
    expect(visibleProcurements([a, b, c], query: 'sug').map((e) => e['id']), ['P2']);
    expect(visibleProcurements([a, b, c], query: 'p3').map((e) => e['id']), ['P3']);
    expect(visibleProcurements([a, b, c], query: 'ada', bakery: true).map((e) => e['id']), ['P1']);
    expect(visibleProcurements([a, b, c], query: 'ada').length, 0);
  });

  test('newest first and grouped by day with totals', () {
    final days = groupByDay(visibleProcurements([c, b, a]));
    expect(days.length, 2);
    expect(days.first.rows.map((e) => e['id']), ['P1', 'P2']);
    expect((days.first.totalCost, days.first.totalQuantity), (150.0, 3.0));
  });

  test('cost per kg', () {
    expect(costPerKg({'unit': 'kg', 'cost': 800, 'purchaseUnit': 'bag', 'purchaseUnitCost': 40000}), 800);
    expect(costPerKg({'unit': 'pcs', 'purchaseUnit': 'bag', 'purchaseUnitCost': 40000, 'bagWeightKg': 50}), 800);
    expect(costPerKg({'unit': 'pcs', 'purchaseUnit': 'pcs', 'purchaseUnitCost': 40}), 40);
  });

  test('labels', () {
    expect(createdByLabel({'createdByName': '', 'createdByEmail': 'x@y'}), 'x@y');
    expect(bakerySummary({'supplierName': 'Acme'}, 1), '1 item · Acme · Baker: Unknown baker · Rep: Unknown rep');
  });
}

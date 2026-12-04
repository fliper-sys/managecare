import 'package:business_manager/features/inventory/expiry_math.dart';
import 'package:business_manager/services/inventory_expiry_service.dart';
import 'package:flutter_test/flutter_test.dart';

InventoryExpiryAlert a(int days, {String name = 'Flour', String? batch, double qty = 2}) {
  final d = DateTime.now().add(Duration(days: days));
  return InventoryExpiryAlert(productId: 'p', productName: name, category: 'Ingredient', unit: 'kg', quantity: qty, expiryDate: DateTime(d.year, d.month, d.day), isBatchTracked: batch != null, source: 'inventory', batchId: 'b1', batchLabel: batch);
}

void main() {
  test('severity and filters', () {
    expect(severityOf(a(-1)), ExpirySeverity.expired);
    expect(severityOf(a(0)), ExpirySeverity.today);
    expect(severityOf(a(5)), ExpirySeverity.soon);
    expect(severityOf(a(20)), ExpirySeverity.ok);
    final all = [a(-1), a(0), a(5), a(20), a(60)];
    expect(filterExpiry(all, filter: ExpiryFilter.expired).length, 1);
    expect(filterExpiry(all, filter: ExpiryFilter.week).length, 2);
    expect(filterExpiry(all, filter: ExpiryFilter.month).length, 3);
    expect(filterExpiry(all).length, 5);
  });
  test('search covers batch label and category', () {
    final all = [a(3, batch: 'MAY-1'), a(3, name: 'Sugar')];
    expect(filterExpiry(all, query: 'may').length, 1);
    expect(filterExpiry(all, query: 'ingredient').length, 2);
  });
  test('texts', () {
    expect(badgeText(a(0)), 'Today');
    expect(badgeText(a(3)), '3d');
    expect(statusText(a(1)), 'This stock expires in 1 day.');
    expect(quantityText(a(1, qty: 2.5)), '2.50 kg');
    expect(sourceText(a(1, batch: 'X')), 'Batch X');
    expect(sourceText(a(1)), 'Inventory item');
  });
}

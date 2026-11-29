import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/core/utils/worker_permissions.dart';

void main() {
  test('only owners, managers and full-access admin roles may refund or delete sales', () {
    for (final r in ['owner', 'Owner', 'manager', 'MANAGER', 'admin', 'sub_admin']) {
      expect(WorkerPermissions.canRefundOrDeleteSales(r), true, reason: r);
    }
    for (final r in ['cashier', 'staff', 'worker', 'sales_rep', 'supervisor', 'store_keeper', 'pharmacist', '']) {
      expect(WorkerPermissions.canRefundOrDeleteSales(r), false, reason: r);
    }
  });
}

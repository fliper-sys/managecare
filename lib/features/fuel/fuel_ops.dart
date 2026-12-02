import 'package:flutter/material.dart';

import '../../core/constants/routes.dart';
import '../../core/utils/worker_permissions.dart';

/// Which fuel-station tools one person may use. Same rules as the old gas
/// dashboard, kept here as plain data so they can be tested.
@immutable
class FuelAccess {
  const FuelAccess({
    required this.petroleum,
    required this.hasFull,
    required this.isPumpOperator,
    required this.isMiniMartSeller,
    required this.isStaff,
    required this.canFuelStock,
    required this.canPumpConfig,
    required this.canProcurement,
    required this.canExpenses,
  });

  final bool petroleum;
  final bool hasFull;
  final bool isPumpOperator;
  final bool isMiniMartSeller;
  final bool isStaff;
  final bool canFuelStock;
  final bool canPumpConfig;
  final bool canProcurement;
  final bool canExpenses;

  /// Gas stations show every tool to everyone; petroleum stations narrow it by role.
  bool get showAll => !petroleum || hasFull;

  factory FuelAccess.from({
    required bool petroleum,
    required bool isOwner,
    required String role,
    required List<String> permissions,
  }) {
    final r = WorkerPermissions.normalizeRole(role);
    final full = isOwner || const ['owner', 'admin', 'sub_admin', 'manager', 'fuel_manager'].contains(r);
    return FuelAccess(
      petroleum: petroleum,
      hasFull: full,
      isPumpOperator: petroleum && r == 'pump_operator',
      isMiniMartSeller: petroleum && (r == 'sales_rep' || r == 'cashier'),
      isStaff: petroleum && r == 'staff',
      canFuelStock: full || WorkerPermissions.canAccessFuelStockForUser(role, permissions),
      canPumpConfig: full || WorkerPermissions.canAccessPumpConfigurationForUser(role, permissions),
      canProcurement: full || WorkerPermissions.canAccessProcurementForUser(role, permissions),
      canExpenses: full || WorkerPermissions.canAccessExpensesForUser(role, permissions),
    );
  }
}

enum FuelOpId { pumpSale, fuelStock, upload, uploadHistory, uploadReview, uploadStatus, pumpConfig, shopPos, procurement, expenses, bankDeposits, cashTracking, printer, support, history }

@immutable
class FuelOp {
  const FuelOp(this.id, this.title, this.icon, {this.route, this.badge});
  final FuelOpId id;
  final String title;
  final IconData icon;

  /// Null for tools that are not a route (customer care opens WhatsApp).
  final String? route;
  final int? badge;
}

/// The tools to show, in the old dashboard's order.
List<FuelOp> fuelOperations(FuelAccess a, {int pendingReview = 0, int declined = 0}) {
  final p = a.petroleum;
  String r(String gas, String petrol) => p ? petrol : gas;
  final pumpish = a.showAll || a.isPumpOperator || a.isStaff;
  final shopish = a.showAll || a.isMiniMartSeller || a.isStaff;
  return [
    if (pumpish) FuelOp(FuelOpId.pumpSale, 'Pump sale', Icons.local_gas_station, route: r(Routes.gasPump, Routes.petroleumPump)),
    if (a.canFuelStock) FuelOp(FuelOpId.fuelStock, 'Fuel stock', Icons.inventory_2_outlined, route: r(Routes.gasStock, Routes.petroleumStock)),
    if (pumpish) FuelOp(FuelOpId.upload, 'Pump upload', Icons.cloud_upload_outlined, route: r(Routes.gasPumpUpload, Routes.petroleumPumpUpload)),
    if (pumpish)
      FuelOp(FuelOpId.uploadHistory, 'Upload history', Icons.fact_check_outlined,
          route: r(Routes.gasPumpUploadHistory, Routes.petroleumPumpUploadHistory), badge: a.isPumpOperator && declined > 0 ? declined : null),
    if (p && a.hasFull)
      FuelOp(FuelOpId.uploadReview, 'Upload review', Icons.pending_actions_outlined, route: Routes.petroleumPumpUploadReview, badge: pendingReview > 0 ? pendingReview : null),
    if (p && (a.isPumpOperator || a.hasFull))
      FuelOp(FuelOpId.uploadStatus, 'Upload status', Icons.assignment_return_outlined, route: Routes.petroleumDeclinedPumpUploads, badge: declined > 0 ? declined : null),
    if (a.canPumpConfig) FuelOp(FuelOpId.pumpConfig, 'Pump config', Icons.tune_outlined, route: r(Routes.gasPumpConfiguration, Routes.petroleumPumpConfiguration)),
    if (shopish) const FuelOp(FuelOpId.shopPos, 'Shop POS', Icons.point_of_sale, route: Routes.retailPos),
    if (a.canProcurement) const FuelOp(FuelOpId.procurement, 'Procurement', Icons.shopping_bag_outlined, route: Routes.procurement),
    if (a.canExpenses) const FuelOp(FuelOpId.expenses, 'Expenses', Icons.receipt_long_outlined, route: Routes.expenseReport),
    if (p && a.hasFull) const FuelOp(FuelOpId.bankDeposits, 'Bank deposits', Icons.account_balance_outlined, route: Routes.petroleumBankDeposits),
    if (p && a.hasFull) const FuelOp(FuelOpId.cashTracking, 'Cash tracking', Icons.payments_outlined, route: Routes.petroleumCashTracking),
    if (a.showAll) const FuelOp(FuelOpId.printer, 'Printer settings', Icons.print_outlined, route: Routes.printerSettings),
    if (a.showAll) const FuelOp(FuelOpId.support, 'Customer care', Icons.support_agent_rounded),
    if (shopish) FuelOp(FuelOpId.history, 'History', Icons.history, route: r(Routes.gasSalesHistory, Routes.petroleumSalesHistory)),
  ];
}

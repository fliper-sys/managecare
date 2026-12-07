import 'package:flutter/material.dart';

import '../../../core/constants/routes.dart';
import '../../../core/utils/worker_permissions.dart';

/// One tool on the retail or bakery home. [route] is null for customer care,
/// which opens WhatsApp instead of a screen.
@immutable
class RetailTool {
  const RetailTool(this.id, this.label, this.icon, {this.route});
  final String id;
  final String label;
  final IconData icon;
  final String? route;
}

@immutable
class RetailToolGroup {
  const RetailToolGroup(this.title, this.tools);
  final String title;
  final List<RetailTool> tools;
}

/// Everything the old retail and bakery dashboards could open, grouped, so the
/// v2 home has no screen the owner used to reach and now cannot. Bakeries get
/// their own names and the bakery-only tools (resupply, bakery procurements,
/// baker performance, distributor sales).
List<RetailToolGroup> retailToolGroups({required bool bakery}) {
  final b = bakery;
  return [
    RetailToolGroup('Sell', [
      RetailTool('pos', b ? 'Bakery POS' : 'Open POS', Icons.point_of_sale, route: Routes.retailPos),
      RetailTool('sales_history', 'Sales history', Icons.receipt_long_rounded, route: Routes.salesHistory),
      RetailTool('refunds', 'Refunds', Icons.assignment_return_outlined, route: Routes.refundHistory),
      RetailTool('customers', 'Customers', Icons.people_outline, route: Routes.customers),
      if (b) RetailTool('distributors', 'Distributor sales', Icons.local_shipping_outlined, route: Routes.distributorSalesReport),
    ]),
    RetailToolGroup(b ? 'Bakes & stock' : 'Stock', [
      RetailTool('add_item', b ? 'Add bakery item' : 'Add product', Icons.add_box_outlined, route: Routes.retailAddProduct),
      RetailTool('inventory', 'Inventory', Icons.inventory_2_outlined, route: Routes.inventory),
      RetailTool('low_stock', b ? 'Low batches' : 'Low stock', Icons.warning_amber_rounded, route: Routes.lowStockProducts),
      RetailTool('expiry', b ? 'Freshness tracker' : 'Expiry tracker', Icons.event_busy_outlined, route: Routes.expiryTracker),
      if (b) RetailTool('resupply', 'Record resupply', Icons.playlist_add_check, route: Routes.bakeryResupply),
    ]),
    RetailToolGroup('Buy', [
      RetailTool('procurement', b ? 'Procurement' : 'Procurement', Icons.shopping_bag_outlined, route: b ? Routes.bakeryProcurements : Routes.procurement),
      RetailTool('procurement_history', 'Procurement history', Icons.history, route: Routes.procurementHistory),
      RetailTool('suppliers', b ? 'Ingredient suppliers' : 'Suppliers', Icons.local_shipping, route: Routes.retailSuppliers),
      RetailTool('stores', b ? 'Outlets' : 'Stores', Icons.storefront_outlined, route: Routes.retailStores),
    ]),
    RetailToolGroup('Reports & money', [
      RetailTool('reports', 'Reports', Icons.bar_chart, route: Routes.retailStoreReports),
      RetailTool('inventory_report', 'Inventory report', Icons.fact_check_outlined, route: Routes.inventoryReport),
      if (b) RetailTool('baker_performance', 'Baker performance', Icons.trending_up, route: Routes.bakeryBakerPerformanceReport),
      RetailTool('customer_report', 'Customer report', Icons.groups_outlined, route: Routes.customerReport),
      RetailTool('expenses', 'Expenses', Icons.receipt_outlined, route: Routes.expenseReport),
    ]),
    RetailToolGroup('Team & setup', [
      RetailTool('workers', 'Workers', Icons.groups_2_outlined, route: Routes.workers),
      RetailTool('attendance', 'Attendance', Icons.how_to_reg_outlined, route: Routes.attendance),
      RetailTool('printer', 'Printer settings', Icons.print_outlined, route: Routes.printerSettings),
      const RetailTool('support', 'Customer care', Icons.support_agent_rounded),
    ]),
  ];
}

/// Tools whose label contains [query] (case-insensitive), keeping non-empty groups.
List<RetailToolGroup> filterRetailTools(List<RetailToolGroup> groups, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return groups;
  return [
    for (final g in groups)
      if (g.tools.any((t) => t.label.toLowerCase().contains(q)))
        RetailToolGroup(g.title, [for (final t in g.tools) if (t.label.toLowerCase().contains(q)) t]),
  ];
}

/// Which retail and bakery tools one person may open. Same rules as the old
/// dashboard: owners and the full-access roles open everything; a worker's
/// tiles are decided by their role and any permissions the admin set, and a
/// tool they cannot open is shown locked instead of hidden.
@immutable
class RetailAccess {
  const RetailAccess({
    required this.full,
    required this.canSell,
    required this.canSeeSales,
    required this.canRefund,
    required this.canViewInventory,
    required this.canManageInventory,
    required this.canProcure,
    required this.canReports,
    required this.canExpenses,
    required this.canStaff,
    required this.canAttendance,
  });

  final bool full;
  final bool canSell;
  final bool canSeeSales;
  final bool canRefund;
  final bool canViewInventory;
  final bool canManageInventory;
  final bool canProcure;
  final bool canReports;
  final bool canExpenses;
  final bool canStaff;
  final bool canAttendance;

  factory RetailAccess.from({required bool isOwner, required String role, required List<String> permissions}) {
    final r = WorkerPermissions.normalizeRole(role);
    final full = isOwner || const ['owner', 'admin', 'sub_admin', 'manager'].contains(r);
    bool eff(String p) => full || WorkerPermissions.hasEffectivePermission(role, permissions, p);
    final sell = full || WorkerPermissions.canManageSalesForUser(role, permissions);
    final analytics = full || WorkerPermissions.canViewAnalyticsForUser(role, permissions);
    return RetailAccess(
      full: full,
      canSell: sell,
      canSeeSales: sell || analytics,
      canRefund: full || WorkerPermissions.canRefundOrDeleteSales(role),
      canViewInventory: full || WorkerPermissions.canViewInventoryForUser(role, permissions),
      canManageInventory: full || WorkerPermissions.canManageInventoryForUser(role, permissions),
      canProcure: full || WorkerPermissions.canAccessProcurementForUser(role, permissions),
      canReports: full || WorkerPermissions.canAccessReportsForUser(role, permissions),
      canExpenses: full || WorkerPermissions.canAccessExpensesForUser(role, permissions),
      canStaff: full || WorkerPermissions.canManageStaffForUser(role, permissions),
      canAttendance: eff('attendance') || WorkerPermissions.canAttendanceForUser(role, permissions),
    );
  }

  /// Whether the tool with [id] (see [retailToolGroups]) may be opened.
  bool allows(String id) {
    switch (id) {
      case 'pos':
      case 'customers':
        return canSell;
      case 'sales_history':
        return canSeeSales;
      case 'refunds':
        return canRefund;
      case 'distributors':
        return canReports || canSeeSales;
      case 'add_item':
      case 'expiry':
      case 'resupply':
      case 'inventory':
        return canManageInventory;
      case 'low_stock':
        return canManageInventory || canViewInventory;
      case 'procurement':
      case 'procurement_history':
      case 'suppliers':
        return canProcure;
      case 'stores':
      case 'printer':
        return full;
      case 'reports':
      case 'baker_performance':
      case 'customer_report':
        return canReports;
      case 'inventory_report':
        return canReports || canManageInventory;
      case 'expenses':
        return canExpenses;
      case 'workers':
        return canStaff;
      case 'attendance':
        return canAttendance;
      default:
        return true; // customer care and anything new
    }
  }
}

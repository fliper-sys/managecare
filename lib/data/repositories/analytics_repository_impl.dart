import '../../domain/repositories/analytics_repository.dart';
import 'customer_repository_supabase.dart';
import 'inventory_repository_supabase.dart';
import 'sales_repository_supabase.dart';

/// Analytics computed from the business's sales, inventory and customers as
/// served by the ManageCare backend.
class AnalyticsRepositoryImpl implements AnalyticsRepository {
  AnalyticsRepositoryImpl();

  static List<Map<String, dynamic>> _maps(dynamic rows) => rows is List
      ? rows
          .whereType<Map>()
          .map((r) => Map<String, dynamic>.from(r))
          .toList()
      : const [];

  static double _amount(Map<String, dynamic> row) {
    final v = row['total_amount'] ??
        row['totalAmount'] ??
        row['final_amount'] ??
        row['finalAmount'] ??
        row['total'] ??
        row['amount'];
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0;
  }

  static DateTime _date(Map<String, dynamic> row) {
    final v = row['created_at'] ?? row['createdAt'] ?? row['timestamp'];
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    return (DateTime.tryParse(v?.toString() ?? '') ?? DateTime.now())
        .toLocal();
  }

  Future<List<Map<String, dynamic>>> _salesBetween(
    String businessId,
    DateTime startDate,
    DateTime endDate,
  ) async {
    final rows = _maps(await SalesRepositorySupabase().getSales(
      businessId,
      filters: {
        'startDate': startDate.toUtc().toIso8601String(),
        'endDate': endDate.toUtc().toIso8601String(),
      },
    ));
    // Guard against a server that ignores the range.
    return rows.where((r) {
      final d = _date(r);
      return !d.isBefore(startDate) && !d.isAfter(endDate);
    }).toList();
  }

  @override
  Future<dynamic> getSalesAnalytics(String businessId,
      {required DateTime startDate, required DateTime endDate}) async {
    final sales = await _salesBetween(businessId, startDate, endDate);
    final total = sales.fold<double>(0, (sum, r) => sum + _amount(r));
    return {
      'totalSales': total,
      'totalTransactions': sales.length,
      'averageTransactionValue': sales.isNotEmpty ? total / sales.length : 0,
    };
  }

  @override
  Future<dynamic> getInventoryAnalytics(String businessId) async {
    final items = _maps(await InventoryRepositorySupabase().getInventory(
      businessId,
    ));
    final now = DateTime.now();
    var lowStock = 0;
    var expired = 0;
    for (final item in items) {
      final qty = ((item['quantity'] ?? item['stock']) as num?)?.toInt() ?? 0;
      final expiry =
          DateTime.tryParse((item['expiryDate'] ?? item['expiry_date'] ?? '')
              .toString());
      if (qty < 10) lowStock++;
      if (expiry != null && expiry.isBefore(now)) expired++;
    }
    return {
      'totalItems': items.length,
      'lowStockItems': lowStock,
      'expiredItems': expired,
    };
  }

  @override
  Future<dynamic> getCustomerAnalytics(String businessId) async {
    final customers = _maps(await CustomerRepositorySupabase().getCustomers(
      businessId,
    ));
    final active = customers
        .where((c) => (c['isActive'] ?? c['is_active']) != false)
        .length;
    return {
      'totalCustomers': customers.length,
      'activeCustomers': active,
    };
  }

  @override
  Future<dynamic> getRevenueReport(String businessId,
      {required DateTime startDate, required DateTime endDate}) async {
    final sales = await _salesBetween(businessId, startDate, endDate);
    var total = 0.0;
    final byDay = <String, double>{};
    for (final row in sales) {
      final amount = _amount(row);
      final d = _date(row);
      final key = '${d.year}-${d.month}-${d.day}';
      total += amount;
      byDay[key] = (byDay[key] ?? 0) + amount;
    }
    return {'totalRevenue': total, 'revenueByDay': byDay};
  }
}

import 'alert_repository.dart';
import 'inventory_repository_supabase.dart';

class AlertRepositoryImpl implements AlertRepository {
  AlertRepositoryImpl();

  @override
  Future<List<Map<String, dynamic>>> getAlerts(
    String businessId, {
    String? type,
  }) async {
    if (type != null && type != 'stock_alert') return const [];

    final rows = await InventoryRepositorySupabase().getInventory(businessId);
    final alerts = <Map<String, dynamic>>[];
    for (final row in rows.whereType<Map>()) {
      final item = Map<String, dynamic>.from(row);
      final stock =
          ((item['quantity'] ?? item['stock']) as num?)?.toInt() ?? 0;
      final min = ((item['minStockLevel'] ?? item['min_stock_level']) as num?)
              ?.toInt() ??
          5;
      if (stock > min) continue;
      alerts.add({
        'type': 'stock_alert',
        'productId': (item['id'] ?? '').toString(),
        'productName': (item['name'] ?? 'Product').toString(),
        'currentStock': stock,
        'minStock': min,
      });
    }
    alerts.sort((a, b) =>
        (a['currentStock'] as int).compareTo(b['currentStock'] as int));
    return alerts;
  }
}

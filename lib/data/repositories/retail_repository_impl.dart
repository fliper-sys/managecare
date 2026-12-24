import '../../domain/repositories/retail_repository.dart';
import '../../services/firestore_compat.dart';
import 'inventory_repository_supabase.dart';
import 'sales_repository_supabase.dart';

class RetailRepositoryImpl implements RetailRepository {
  List<Map<String, dynamic>> _maps(List<dynamic> rows) => rows
      .whereType<Map>()
      .map((m) => Map<String, dynamic>.from(m))
      .toList();

  @override
  Future<List<Map<String, dynamic>>> getWholesaleOrders(
      String businessId) async {
    final snap = await FirebaseFirestore.instance
        .collection('businesses/$businessId/wholesale_orders')
        .orderBy('createdAt', descending: true)
        .limit(50)
        .get();
    return snap.docs
        .map((d) => <String, dynamic>{...d.data(), 'id': d.id})
        .toList();
  }

  @override
  Future<List<Map<String, dynamic>>> getInventory(String businessId) async =>
      _maps(await InventoryRepositorySupabase().getInventory(businessId));

  @override
  Future<List<Map<String, dynamic>>> getSales(String businessId) async =>
      _maps(await SalesRepositorySupabase().getSales(businessId));
}

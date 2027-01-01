import '../../domain/repositories/auto_repository.dart';
import '../../services/auto_collections.dart';

class AutoRepositoryImpl implements AutoRepository {
  Future<List<Map<String, dynamic>>> _list(
    String businessId,
    String name, {
    required String orderBy,
    bool descending = false,
    required int limit,
  }) async {
    final snap = await autoCol(businessId, name)
        .orderBy(orderBy, descending: descending)
        .limit(limit)
        .get();
    return snap.docs
        .map((d) => <String, dynamic>{...d.data(), 'id': d.id})
        .toList();
  }

  @override
  Future<Map<String, dynamic>> getDashboardStats(String businessId) async {
    final snap = await autoCol(businessId, 'serviceOrders').get();
    int count(String status) =>
        snap.docs.where((d) => (d.data()['status'] as String? ?? '') == status).length;

    return <String, dynamic>{
      'active': count('In Progress'),
      'pending': count('Pending'),
      'completed': count('Completed'),
    };
  }

  @override
  Future<List<Map<String, dynamic>>> getServiceOrders(String businessId) =>
      _list(businessId, 'serviceOrders',
          orderBy: 'createdAt', descending: true, limit: 50);

  @override
  Future<List<Map<String, dynamic>>> getJobCards(String businessId) =>
      _list(businessId, 'jobCards',
          orderBy: 'createdAt', descending: true, limit: 50);

  @override
  Future<List<Map<String, dynamic>>> getVehicles(String businessId) =>
      _list(businessId, 'vehicles',
          orderBy: 'lastServiceDate', descending: true, limit: 50);

  @override
  Future<List<Map<String, dynamic>>> getInvoices(String businessId) =>
      _list(businessId, 'invoices',
          orderBy: 'createdAt', descending: true, limit: 50);

  @override
  Future<List<Map<String, dynamic>>> getBookings(String businessId) =>
      _list(businessId, 'bookings',
          orderBy: 'bookingDate', descending: true, limit: 50);

  @override
  Future<List<Map<String, dynamic>>> getParts(String businessId) =>
      _list(businessId, 'parts', orderBy: 'name', limit: 200);

  @override
  Future<List<Map<String, dynamic>>> getServices(String businessId) =>
      _list(businessId, 'services', orderBy: 'name', limit: 200);
}

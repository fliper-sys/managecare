import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../../data/local/database_helper.dart';
import '../../../data/repositories/customer_repository_impl.dart';
import 'customer_math.dart';

enum CustomerSaveResult { synced, offline }

/// Saves a customer the way the old screen did: try the backend, keep a local
/// copy, and queue it for sync when the backend did not answer with an id.
/// No BuildContext in here.
class CustomerSaver {
  CustomerSaver({CustomerRepositoryImpl? repository}) : _repo = repository ?? CustomerRepositoryImpl(firestore: FirebaseFirestore.instance);
  final CustomerRepositoryImpl _repo;

  DatabaseHelper? get _db {
    try {
      return DatabaseHelper.instance;
    } catch (_) {
      return null;
    }
  }

  Future<CustomerSaveResult> save(String businessId, CustomerInput input) async {
    final now = DateTime.now();
    final payload = customerPayload(businessId, input, now);
    final db = _db;
    try {
      final result = await _repo.addCustomer(Map.from(payload));
      final remoteId = (result is Map) ? (result['id'] as String?) : null;
      final localId = remoteId ?? DateTime.now().millisecondsSinceEpoch.toString();
      await _local(db, localCustomer(businessId, localId, input, now, synced: remoteId != null));
      if (remoteId == null) await _queue(db, localId, payload);
      return remoteId != null ? CustomerSaveResult.synced : CustomerSaveResult.offline;
    } catch (_) {
      final localId = DateTime.now().millisecondsSinceEpoch.toString();
      await _local(db, localCustomer(businessId, localId, input, now, synced: false));
      await _queue(db, localId, payload);
      return CustomerSaveResult.offline;
    }
  }

  Future<void> _local(DatabaseHelper? db, Map<String, dynamic> row) async {
    if (db == null) return;
    try {
      await db.insert('customers', row);
    } catch (e) {
      debugPrint('[CustomerSaver] failed to insert local customer: $e');
    }
  }

  Future<void> _queue(DatabaseHelper? db, String id, Map<String, dynamic> payload) async {
    if (db == null) return;
    try {
      await db.addToSyncQueue(entityType: 'customer', entityId: id, action: 'create', data: {...payload, 'id': id});
    } catch (e) {
      debugPrint('[CustomerSaver] failed to queue customer for sync: $e');
    }
  }
}

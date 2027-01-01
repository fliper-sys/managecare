import 'firestore_compat.dart';
import '../data/models/batch_operation_model.dart';
import 'managecare_api_client.dart';

/// Runs bulk inventory, price and customer updates through the ManageCare API
/// and records progress in the user's batch_operations list.
class BatchOperationsService {
  final FirebaseFirestore _firestore;
  final ManagecareApiClient _api = ManagecareApiClient.instance;

  /// Items are updated one request at a time, so progress is reported after
  /// every chunk of this size.
  static const int CHUNK_SIZE = 25;

  BatchOperationsService({required FirebaseFirestore firestore})
      : _firestore = firestore;

  /// Runs [action] for each id in chunks. Stops at the first failure.
  Future<int> _forEachChunked(
    List<String> ids,
    Future<void> Function(String id) action,
    void Function(int, int)? onProgress,
  ) async {
    var done = 0;
    for (var i = 0; i < ids.length; i += CHUNK_SIZE) {
      final end = i + CHUNK_SIZE > ids.length ? ids.length : i + CHUNK_SIZE;
      await Future.wait(ids.sublist(i, end).map(action));
      done = end;
      onProgress?.call(done, ids.length);
    }
    return done;
  }

  Future<bool> _finish(
    String businessId,
    String operationId,
    Future<int> Function() run,
    String label,
  ) async {
    try {
      print('[BatchOperationsService] ▶ Executing $label: $operationId');
      final processed = await run();
      await _updateOperationStatus(
        businessId,
        operationId,
        BatchOperationStatus.completed,
        processedCount: processed,
      );
      print('[BatchOperationsService] ✓ $label completed successfully');
      return true;
    } catch (e) {
      print('[BatchOperationsService] ✗ Error executing $label: $e');
      await _updateOperationStatus(
        businessId,
        operationId,
        BatchOperationStatus.failed,
        errorDetails: e.toString(),
      );
      return false;
    }
  }

  /// Execute batch price update operation
  Future<bool> executePriceUpdate({
    required String businessId,
    required String operationId,
    required List<String> productIds,
    required double newPrice,
    double? discountPercentage,
    void Function(int, int)? onProgress,
  }) =>
      _finish(
        businessId,
        operationId,
        () => _forEachChunked(
          productIds,
          (id) => _api.put(
            '/api/inventory/$businessId/$id',
            body: {'unit_price': newPrice},
          ),
          onProgress,
        ),
        'price update',
      );

  /// Execute batch inventory update operation
  Future<bool> executeBulkInventoryUpdate({
    required String businessId,
    required String operationId,
    required Map<String, int> productIdToQuantity,
    required String operation, // 'add', 'set', 'subtract'
    void Function(int, int)? onProgress,
  }) {
    final mapped = switch (operation) {
      'add' => 'increment',
      'subtract' => 'decrement',
      _ => 'set',
    };
    return _finish(
      businessId,
      operationId,
      () => _forEachChunked(
        productIdToQuantity.keys.toList(),
        (id) => _api.patch(
          '/api/inventory/$businessId/$id/quantity',
          body: {'quantity': productIdToQuantity[id] ?? 0, 'operation': mapped},
        ),
        onProgress,
      ),
      'inventory update',
    );
  }

  /// Execute batch customer data update
  Future<bool> executeBulkCustomerUpdate({
    required String businessId,
    required String operationId,
    required Map<String, Map<String, dynamic>> customerUpdates,
    void Function(int, int)? onProgress,
  }) =>
      _finish(
        businessId,
        operationId,
        () => _forEachChunked(
          customerUpdates.keys.toList(),
          (id) => _api.put(
            '/api/customers/$businessId/$id',
            body: customerUpdates[id] ?? const {},
          ),
          onProgress,
        ),
        'customer update',
      );

  /// Update batch operation status
  Future<void> _updateOperationStatus(
    String businessId,
    String operationId,
    BatchOperationStatus status, {
    int? processedCount,
    String? errorDetails,
  }) async {
    try {
      final updateData = {
        'status': status.toString().split('.').last,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (processedCount != null) {
        updateData['processed'] = processedCount.toString();
      }

      if (errorDetails != null) {
        updateData['errorDetails'] = errorDetails;
      }

      if (status == BatchOperationStatus.completed) {
        updateData['completedAt'] = FieldValue.serverTimestamp();
      }

      await _firestore
          .collection('batch_operations')
          .doc(operationId)
          .update(updateData);

      print('[BatchOperationsService] ✓ Operation status updated: $status');
    } catch (e) {
      print('[BatchOperationsService] ✗ Error updating operation status: $e');
    }
  }

  /// Get operation details
  Future<BatchOperation?> getOperationDetails(
    String businessId,
    String operationId,
  ) async {
    try {
      final doc = await _firestore
          .collection('batch_operations')
          .doc(operationId)
          .get();

      if (!doc.exists) return null;

      return BatchOperation.fromJson(
          {...doc.data() as Map<String, dynamic>, 'id': doc.id});
    } catch (e) {
      print('[BatchOperationsService] ✗ Error getting operation details: $e');
      return null;
    }
  }

  /// Stream operation progress
  Stream<BatchOperation?> streamOperationProgress(String operationId) {
    return _firestore
        .collection('batch_operations')
        .doc(operationId)
        .snapshots()
        .map((doc) {
      if (!doc.exists) return null;
      return BatchOperation.fromJson(
          {...doc.data() as Map<String, dynamic>, 'id': doc.id});
    }).handleError((e) {
      print('[BatchOperationsService] ✗ Stream error: $e');
    });
  }

  /// Cancel batch operation
  Future<bool> cancelOperation(
    String businessId,
    String operationId,
  ) async {
    try {
      print('[BatchOperationsService] ▶ Cancelling operation: $operationId');

      await _firestore.collection('batch_operations').doc(operationId).update({
        'status': 'cancelled',
        'updatedAt': FieldValue.serverTimestamp(),
      });

      print('[BatchOperationsService] ✓ Operation cancelled successfully');
      return true;
    } catch (e) {
      print('[BatchOperationsService] ✗ Error cancelling operation: $e');
      return false;
    }
  }

  /// Retry failed operation
  Future<bool> retryOperation(
    String businessId,
    String operationId,
  ) async {
    try {
      print('[BatchOperationsService] ▶ Retrying operation: $operationId');

      final operation = await getOperationDetails(businessId, operationId);
      if (operation == null) {
        print('[BatchOperationsService] ✗ Operation not found');
        return false;
      }

      // Reset operation status
      await _firestore.collection('batch_operations').doc(operationId).update({
        'status': 'processing',
        'processedProducts': 0,
        'errorDetails': null,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // Re-execute based on operation type
      switch (operation.type) {
        case BatchOperationType.priceUpdate:
          return await executePriceUpdate(
            businessId: businessId,
            operationId: operationId,
            productIds: operation.targetProductIds,
            newPrice: operation.operationData['newPrice'] ?? 0.0,
            discountPercentage: operation.operationData['discountPercentage'],
          );
        case BatchOperationType.stockUpdate:
          // Parse inventory update data
          return await executeBulkInventoryUpdate(
            businessId: businessId,
            operationId: operationId,
            productIdToQuantity:
                Map.from(operation.operationData['quantities'] ?? {}),
            operation: operation.operationData['operation'] ?? 'set',
          );
        case BatchOperationType.deleteProducts:
          return await executeBulkCustomerUpdate(
            businessId: businessId,
            operationId: operationId,
            customerUpdates: Map.from(operation.operationData['updates'] ?? {}),
          );
        default:
          print('[BatchOperationsService] ✗ Unknown operation type');
          return false;
      }
    } catch (e) {
      print('[BatchOperationsService] ✗ Error retrying operation: $e');
      return false;
    }
  }
}


/// The procurement submit pipeline, moved out of the screen unchanged:
/// resolve the store name, build the batch, record it, then email the owner.
/// It holds no BuildContext so the screen only has to show the outcome.
library;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/repositories/procurement_repository.dart';
import '../../../services/managecare_api_client.dart';
import '../../../services/notification_and_email_service.dart';
import 'procurement_math.dart';

/// What the confirm sheet collects.
class ProcurementDetails {
  const ProcurementDetails({this.supplierId, this.supplierName, this.invoiceRef, this.referenceImageUrl, this.bakerId, this.bakerName, this.salesRepId, this.salesRepName});
  final String? supplierId;
  final String? supplierName;
  final String? invoiceRef;
  final String? referenceImageUrl;
  final String? bakerId;
  final String? bakerName;
  final String? salesRepId;
  final String? salesRepName;
}

/// Who is submitting, and for which business.
class ProcurementActor {
  const ProcurementActor({
    required this.businessId,
    this.businessName,
    this.businessEmail,
    this.ownerId,
    this.userId,
    this.userName,
    this.userEmail,
    this.storeId,
  });
  final String businessId;
  final String? businessName;
  final String? businessEmail;
  final String? ownerId;
  final String? userId;
  final String? userName;
  final String? userEmail;
  final String? storeId;
}

class ProcurementOutcome {
  const ProcurementOutcome.ok(this.id, this.itemCount) : error = null;
  const ProcurementOutcome.failed(this.error)
      : id = null,
        itemCount = 0;
  final String? id;
  final int itemCount;
  final String? error;
  bool get ok => id != null;
}

class ProcurementSubmitter {
  ProcurementSubmitter._();
  static bool _busy = false;

  static Future<ProcurementOutcome> submit({
    required ProcurementActor actor,
    required List<ProcurementLine> lines,
    required ProcurementDetails details,
  }) async {
    if (lines.isEmpty) return const ProcurementOutcome.failed('No items selected');
    if (_busy) return const ProcurementOutcome.failed('Already submitting');
    _busy = true;
    try {
      final createdAt = DateTime.now();
      String? storeName;
      if ((actor.storeId ?? '').isNotEmpty) {
        try {
          final stores = await ManagecareApiClient.instance.get('/api/stores/${actor.businessId}') as List;
          final match = stores.cast<Map<String, dynamic>>().firstWhere((s) => s['id'] == actor.storeId, orElse: () => const {});
          storeName = (match['name'] as String?)?.trim();
        } catch (e) {
          debugPrint('[Procurement] Failed to resolve store name: $e');
        }
      }

      final items = batchItems(lines);
      final id = await ProcurementRepository().createBatchProcurement(
        businessId: actor.businessId,
        items: items,
        supplierId: details.supplierId,
        supplierName: details.supplierName,
        invoiceRef: details.invoiceRef,
        referenceImageUrl: details.referenceImageUrl,
        createdById: actor.userId,
        createdByName: actor.userName,
        createdByEmail: actor.userEmail,
        storeId: actor.storeId,
        storeName: storeName,
        bakerId: details.bakerId,
        bakerName: details.bakerName,
        salesRepId: details.salesRepId,
        salesRepName: details.salesRepName,
      );

      await _notifyOwner(actor, id, items, details, storeName, createdAt);
      return ProcurementOutcome.ok(id, items.length);
    } catch (e) {
      debugPrint('[Procurement] Error submitting procurement: $e');
      return const ProcurementOutcome.failed('Error submitting procurement');
    } finally {
      _busy = false;
    }
  }

  /// A failed email never undoes a recorded procurement.
  static Future<void> _notifyOwner(ProcurementActor a, String id, List<Map<String, dynamic>> items, ProcurementDetails d, String? storeName, DateTime createdAt) async {
    var profileEmail = '';
    if ((a.ownerId ?? '').isNotEmpty) {
      try {
        final p = await Supabase.instance.client.from('profiles').select('email').eq('id', a.ownerId as Object).maybeSingle() ?? <String, dynamic>{};
        profileEmail = ((p['email'] as String?) ?? '').trim();
      } catch (e) {
        debugPrint('[Procurement] Failed to resolve owner email: $e');
      }
    }
    final ownerEmail = resolveOwnerEmail(
      profileEmail: profileEmail,
      businessEmail: a.businessEmail ?? '',
      userEmail: a.userEmail ?? '',
      userIsOwner: a.userId != null && a.userId == a.ownerId,
    );
    if (ownerEmail.isEmpty || a.businessName == null) return;
    try {
      final notifier = NotificationAndEmailService();
      final sent = await notifier.sendProcurementNotification(
        ownerEmail: ownerEmail,
        businessName: a.businessName!,
        procurementId: id,
        items: items,
        totalCost: batchTotalCost(items),
        totalQuantity: batchTotalQuantity(items),
        itemsCount: items.length,
        createdByName: (a.userName ?? '').trim().isNotEmpty ? a.userName! : 'Business Team',
        createdByEmail: a.userEmail,
        supplierName: d.supplierName,
        invoiceRef: d.invoiceRef,
        storeName: storeName,
        referenceImageUrl: d.referenceImageUrl,
        createdAt: createdAt,
      );
      try {
        await notifier.logNotificationEvent(businessId: a.businessId, type: 'procurement', channel: 'email', recipient: ownerEmail, success: sent, orderId: id);
      } catch (e) {
        debugPrint('[Procurement] Notification log failed: $e');
      }
    } catch (e) {
      debugPrint('[Procurement] Owner email failed: $e');
    }
  }
}

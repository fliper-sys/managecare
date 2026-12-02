import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/utils/connectivity_helper.dart';
import '../../../presentation/industry_specific/gas/utils/pump_config_cache.dart';
import '../../../presentation/industry_specific/gas/utils/pump_daily_upload_validation.dart';
import '../../../presentation/industry_specific/gas/utils/pump_upload_offline_queue.dart';
import '../../../services/managecare_api_client.dart';
import '../../../services/minio_storage_service.dart';
import 'upload_math.dart';

/// Everything the form hands to the submit step.
class UploadInput {
  UploadInput({
    required this.businessId,
    required this.pump,
    required this.opening,
    required this.closing,
    required this.analogOpening,
    required this.analogClosing,
    required this.shiftOpeningCash,
    required this.shiftCloseCash,
    required this.hasShiftCashEntry,
    required this.breakdown,
    required this.pos,
    required this.photos,
    required this.previousClosing,
    required this.previousAnalogClosing,
    required this.previousShiftClosingCash,
    required this.userId,
    required this.userName,
    this.badgeId,
    this.badgeNumber,
    this.resubmittedFromId,
    this.queuedId,
    this.hasAnalogEntry = false,
  });

  final String businessId;
  final Map<String, dynamic> pump;
  final double opening, closing, analogOpening, analogClosing, shiftOpeningCash, shiftCloseCash, pos;
  final bool hasShiftCashEntry, hasAnalogEntry;
  final List<CashEntry> breakdown;
  final Map<UploadPhoto, PhotoRef> photos;
  final double? previousClosing, previousAnalogClosing, previousShiftClosingCash;
  final String? userId, userName, badgeId, badgeNumber, resubmittedFromId, queuedId;
}

enum UploadOutcome { submitted, queued, duplicate, noPrice, failed }

class UploadResult {
  const UploadResult(this.outcome, [this.error]);
  final UploadOutcome outcome;
  final String? error;
}

/// Submits one pump upload. A port of the old screen's `_saveUpload`; the
/// order of checks, the queue rules and the cleanup are unchanged.
class UploadSubmitter {
  UploadSubmitter({this.onPhotoFailed});

  /// Called with a photo label when its upload fails (the upload is then queued).
  final void Function(String label)? onPhotoFailed;

  Future<UploadResult> submit(UploadInput i) async {
    final cash = cashEntriesTotal(i.breakdown);
    final pumpId = i.pump['id']?.toString() ?? '';
    final productId = i.pump['productId']?.toString() ?? '';
    final fingerprint = uploadFingerprint(
      pumpId: pumpId,
      productId: productId,
      opening: i.opening,
      closing: i.closing,
      analogOpening: i.analogOpening,
      analogClosing: i.analogClosing,
      shiftOpeningCash: i.shiftOpeningCash,
      shiftCloseCash: i.shiftCloseCash,
      cash: cash,
      pos: i.pos,
    );

    final online = await ConnectivityHelper.hasInternetConnection();
    var duplicate = false;
    var price = (i.pump['productPrice'] as num?)?.toDouble() ?? 0.0;
    if (online) {
      final checks = await Future.wait<dynamic>([
        _hasDuplicate(i.businessId, fingerprint, pumpId),
        _resolvePrice(i.businessId, productId, i.pump),
      ]);
      duplicate = checks[0] as bool;
      price = (checks[1] as Map<String, double>)['price'] ?? price;
    }
    if (duplicate) return const UploadResult(UploadOutcome.duplicate);
    if (price <= 0) return const UploadResult(UploadOutcome.noPrice);

    final digitalVolume = i.closing - i.opening;
    final shiftCashDifference = i.shiftCloseCash - i.shiftOpeningCash;
    final cashVolume = cashDerivedVolume(i.shiftOpeningCash, i.shiftCloseCash, price);

    final urls = <UploadPhoto, String?>{for (final p in UploadPhoto.values) p: i.photos[p]?.url};
    var queueForPhotos = false;
    if (online) {
      final labels = {for (final p in UploadPhoto.values) p: uploadPhotoLabel(p).toLowerCase()};
      final got = await Future.wait<String?>([
        for (final p in UploadPhoto.values) _ensureUrl(labels[p]!, i.businessId, i.photos[p]),
      ]);
      for (var k = 0; k < UploadPhoto.values.length; k++) {
        urls[UploadPhoto.values[k]] = got[k];
      }
      if (urls.values.any((u) => u == null)) queueForPhotos = true;
    }

    try {
      final expected = expectedAmount(digitalVolume, price);
      final totalPaid = cash + i.pos;
      final notes = buildDiscrepancyNotes(
        opening: i.opening,
        closing: i.closing,
        analogClosing: i.analogClosing,
        shiftOpeningCash: i.shiftOpeningCash,
        shiftCloseCash: i.shiftCloseCash,
        cash: cash,
        pos: i.pos,
        digitalVolume: digitalVolume,
        shiftCashDifference: shiftCashDifference,
        price: price,
        expectedAmount: expected,
        totalPaid: totalPaid,
        hasShiftCashEntry: i.hasShiftCashEntry,
        hasAnalogEntry: i.hasAnalogEntry,
        previousClosingVolume: i.previousClosing,
        previousAnalogClosingVolume: i.previousAnalogClosing,
        productId: productId,
        shiftOpeningCashPhotoUrl: urls[UploadPhoto.shiftOpeningCash],
        shiftCloseCashPhotoUrl: urls[UploadPhoto.shiftCloseCash],
        openingPhotoUrl: urls[UploadPhoto.opening],
        closingPhotoUrl: urls[UploadPhoto.closing],
      );

      final body = <String, dynamic>{
        'pump_id': pumpId,
        if (i.badgeId != null) 'badge_id': i.badgeId,
        if (i.badgeNumber != null) 'badge_number': i.badgeNumber,
        'pump_number': i.pump['pumpNumber'],
        'product_id': productId,
        'product_name': i.pump['productName'],
        'product_unit': i.pump['productUnit'],
        'product_price': price,
        'opening_volume': i.opening,
        'closing_volume': i.closing,
        'digital_volume': digitalVolume,
        'volume_difference': digitalVolume,
        'analog_opening_volume': i.analogOpening,
        'sold_volume': digitalVolume,
        'cash_derived_volume': cashVolume,
        'analog_closing_volume': i.analogClosing,
        'previous_analog_closing_volume': i.previousAnalogClosing,
        'previous_shift_closing_cash': i.previousShiftClosingCash,
        'previous_closing_volume': i.previousClosing,
        'expected_amount': expected,
        'discrepancy_notes': notes,
        'discrepancy_summary': formatDiscrepancySummary(notes),
        'shift_opening_cash': i.shiftOpeningCash,
        'shift_close_cash': i.shiftCloseCash,
        'shift_cash_difference': shiftCashDifference,
        'today_pump_cash': cash,
        'cash_amount': cash,
        'cash_breakdown': [for (final e in i.breakdown) e.toJson()],
        'pos_amount': i.pos,
        'total_paid': totalPaid,
        'upload_fingerprint': fingerprint,
        'sale_id': null,
        'status': 'pending_review',
        'submitted_at': DateTime.now().toIso8601String(),
        'submitted_by': i.userId,
        'submitted_by_name': i.userName,
        if (i.resubmittedFromId != null) 'resubmitted_from_upload_id': i.resubmittedFromId,
        'shift_opening_cash_photo_url': urls[UploadPhoto.shiftOpeningCash],
        'shift_close_cash_photo_url': urls[UploadPhoto.shiftCloseCash],
        'opening_photo_url': urls[UploadPhoto.opening],
        'closing_photo_url': urls[UploadPhoto.closing],
        'worker_id': i.userId,
        'worker_name': i.userName,
      };
      final paths = <String, String?>{
        'shift_opening_cash_photo_url': i.photos[UploadPhoto.shiftOpeningCash]?.path,
        'shift_close_cash_photo_url': i.photos[UploadPhoto.shiftCloseCash]?.path,
        'opening_photo_url': i.photos[UploadPhoto.opening]?.path,
        'closing_photo_url': i.photos[UploadPhoto.closing]?.path,
      };

      Future<void> queue() => PumpUploadOfflineQueue.enqueue(i.businessId, body, photoPaths: paths, queuedId: i.queuedId);

      var queued = false;
      if (!online || queueForPhotos) {
        await queue();
        queued = true;
      } else {
        try {
          await ManagecareApiClient.instance.post('/api/pumps/${i.businessId}/uploads', body: body);
        } on ManagecareApiException catch (e) {
          if (e.statusCode == 409) return const UploadResult(UploadOutcome.duplicate);
          // The server rejected the data itself; retrying later will not help.
          if (e.statusCode >= 400 && e.statusCode < 500) rethrow;
          await queue();
          queued = true;
        } catch (_) {
          // The connection dropped mid-flight: keep the submission.
          await queue();
          queued = true;
        }
      }

      if (i.queuedId != null && i.queuedId!.isNotEmpty && !queued) {
        await PumpUploadOfflineQueue.remove(i.businessId, i.queuedId!);
      }
      await PumpAnalogClosingCache.save(i.businessId, pumpId, i.analogClosing);
      await PumpUploadDraftCache.clear(i.businessId, pumpId);
      return UploadResult(queued ? UploadOutcome.queued : UploadOutcome.submitted);
    } catch (e) {
      return UploadResult(UploadOutcome.failed, e is ManagecareApiException ? e.message : e.toString());
    }
  }

  Future<bool> _hasDuplicate(String businessId, String fingerprint, String pumpId) async {
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/$businessId/uploads', query: {'pumpId': pumpId, 'limit': '50', 'summary': 'true'});
      final rows = ((r['data'] as List?) ?? []).cast<Map<String, dynamic>>();
      return rows.any((row) => row['upload_fingerprint']?.toString() == fingerprint);
    } catch (e) {
      // The server's unique constraint is the backstop when this pre-check cannot run.
      debugPrint('Duplicate upload check failed: $e');
      return false;
    }
  }

  Future<Map<String, double>> _resolvePrice(String businessId, String productId, Map<String, dynamic> pump) async {
    final fallback = (pump['productPrice'] as num?)?.toDouble() ?? 0.0;
    if (productId.isEmpty) return {'price': fallback};
    Map<String, dynamic>? product;
    try {
      final r = await ManagecareApiClient.instance.get('/api/inventory/$businessId/$productId');
      product = r == null ? null : Map<String, dynamic>.from(r as Map);
    } catch (_) {
      product = null;
    }
    final current = (product?['unit_price'] as num?)?.toDouble() ?? (product?['price'] as num?)?.toDouble() ?? fallback;
    if (current > 0 && (current - fallback).abs() > 0.0001) {
      final pumpId = pump['id']?.toString();
      if (pumpId != null && pumpId.isNotEmpty) {
        try {
          await ManagecareApiClient.instance.put('/api/pumps/$businessId/pumps/$pumpId', body: {'product_price': current});
        } catch (_) {
          // Not fatal: the upload still uses the refreshed price.
        }
        await PumpConfigCache.upsert(businessId, pumpId, {...pump, 'productPrice': current});
      }
    }
    return {'price': current};
  }

  Future<String?> _ensureUrl(String label, String businessId, PhotoRef? ref) async {
    if (ref == null) return null;
    if (ref.url != null && ref.url!.isNotEmpty) return ref.url;
    final path = ref.path;
    if (path == null || path.isEmpty || kIsWeb) return null;
    try {
      return await MinioStorageService().uploadFile(file: File(path), businessId: businessId, folder: 'pump-uploads');
    } catch (_) {
      onPhotoFailed?.call(label);
      return null;
    }
  }
}

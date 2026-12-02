import 'package:flutter/foundation.dart';

/// Notes the cashier can count, highest first.
const uploadDenominations = <int>[1000, 500, 200, 100, 50, 20, 10, 5];

double? uploadNum(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().replaceAll(',', '').trim());
}

/// Typed text to a number; empty or bad text is zero.
double uploadText(String text) => double.tryParse(text.replaceAll(',', '').trim()) ?? 0.0;

/// Pieces typed for a denomination: negative or empty counts are zero.
int uploadPieces(String text) {
  final v = uploadText(text);
  return v <= 0 ? 0 : v.round();
}

@immutable
class CashEntry {
  const CashEntry(this.denomination, this.pieces);
  final int denomination;
  final int pieces;
  int get amount => denomination * pieces;
  Map<String, dynamic> toJson() => {'denomination': denomination, 'pieces': pieces, 'amount': amount};
}

List<CashEntry> cashEntries(Map<int, String> texts) => [for (final d in uploadDenominations) CashEntry(d, uploadPieces(texts[d] ?? ''))];

double cashEntriesTotal(Iterable<CashEntry> e) => e.fold(0.0, (s, x) => s + x.amount);

/// Pieces by denomination from a saved draft or a prefilled upload. Accepts a
/// `{ "500": 4 }` map or a list of `{denomination, pieces|count|quantity}`.
Map<int, int> restoreBreakdown(Object? raw) {
  final out = <int, int>{};
  if (raw is Map) {
    for (final e in raw.entries) {
      final d = int.tryParse(e.key.toString());
      final p = uploadNum(e.value)?.round();
      if (d != null && p != null) out[d] = p;
    }
  } else if (raw is List) {
    for (final item in raw) {
      if (item is! Map) continue;
      final d = uploadNum(item['denomination'])?.round();
      final p = uploadNum(item['pieces'] ?? item['count'] ?? item['quantity'])?.round();
      if (d != null && p != null) out[d] = p;
    }
  }
  return out;
}

/// Meter litres dispensed; never negative.
double meterVolume(double opening, double closing) => (closing - opening).clamp(0.0, 999999999.0);

/// What the meter says the shift should have earned.
double expectedAmount(double volume, double price) => volume <= 0 || price <= 0 ? 0.0 : double.parse((volume * price).toStringAsFixed(2));

/// Volume implied by the cash taken over the shift (recorded for review only).
double cashDerivedVolume(double openingCash, double closeCash, double price) {
  if (price <= 0) return 0.0;
  final diff = (closeCash - openingCash).clamp(0.0, 999999999.0);
  if (diff <= 0) return 0.0;
  final rounded = double.parse((diff / price).toStringAsFixed(6));
  if (rounded <= 0) return 0.001;
  return rounded < 0.000001 ? 0.000001 : rounded;
}

/// Identifies one exact reading so the same upload is not submitted twice.
String uploadFingerprint({
  required String pumpId,
  required String productId,
  required double opening,
  required double closing,
  required double analogOpening,
  required double analogClosing,
  required double shiftOpeningCash,
  required double shiftCloseCash,
  required double cash,
  required double pos,
}) =>
    [pumpId, productId, opening.toStringAsFixed(3), closing.toStringAsFixed(3), analogOpening.toStringAsFixed(3), analogClosing.toStringAsFixed(3), shiftOpeningCash.toStringAsFixed(2), shiftCloseCash.toStringAsFixed(2), cash.toStringAsFixed(2), pos.toStringAsFixed(2)].join('|');

/// The four photos an upload needs.
enum UploadPhoto { shiftOpeningCash, shiftCloseCash, opening, closing }

String uploadPhotoLabel(UploadPhoto p) => switch (p) {
      UploadPhoto.shiftOpeningCash => 'Shift opening cash',
      UploadPhoto.shiftCloseCash => 'Shift close cash',
      UploadPhoto.opening => 'Opening pump volume',
      UploadPhoto.closing => 'Closing pump volume',
    };

/// A photo taken on the device (path) or already uploaded (url).
@immutable
class PhotoRef {
  const PhotoRef({this.url, this.path});
  final String? url;
  final String? path;
  bool get has => (url != null && url!.isNotEmpty) || (path != null && path!.isNotEmpty);
  PhotoRef copyWith({String? url, String? path}) => PhotoRef(url: url ?? this.url, path: path ?? this.path);
}

bool allPhotosTaken(Map<UploadPhoto, PhotoRef> photos) => UploadPhoto.values.every((p) => photos[p]?.has == true || (photos[p]?.url != null || photos[p]?.path != null));

int photosTaken(Map<UploadPhoto, PhotoRef> photos) => UploadPhoto.values.where((p) => photos[p]?.has == true).length;

/// Difference from the previous shift's closing cash, or null with no history.
double? openingCashDiff({required double current, required double? previousClose}) => previousClose == null ? null : current - previousClose;

/// A prefilled number: empty for missing or zero.
String prefillNumber(Object? v) {
  final n = uploadNum(v);
  if (n == null || n == 0) return '';
  return n % 1 == 0 ? n.toStringAsFixed(0) : n.toString();
}

/// Why the form cannot be submitted yet, or null.
String? uploadBlocker({required bool photosOk, required double opening, required double closing}) {
  if (!photosOk) return 'All images (opening, closing, opening cash, closing cash) are required';
  if (closing <= opening) return 'Closing volume must be greater than opening volume';
  return null;
}

/// One waiting upload, flattened for a list row.
@immutable
class OfflineUploadLine {
  const OfflineUploadLine({required this.queuedId, required this.pump, required this.product, required this.opening, required this.closing, required this.volume, required this.paid, required this.queuedAt, required this.photosOnDevice, required this.photosMissing});
  final String queuedId;
  final String pump;
  final String product;
  final double opening, closing, volume, paid;
  final DateTime? queuedAt;

  /// Photos only on this device (not uploaded yet).
  final int photosOnDevice;

  /// Photos with neither a link nor a file on this device.
  final int photosMissing;
}

const _offlinePhotoFields = ['opening_photo_url', 'closing_photo_url', 'shift_opening_cash_photo_url', 'shift_close_cash_photo_url'];

OfflineUploadLine offlineLine(Map<String, dynamic> entry) {
  final body = Map<String, dynamic>.from(entry['body'] as Map? ?? const {});
  final paths = Map<String, dynamic>.from(entry['photoPaths'] as Map? ?? const {});
  var onDevice = 0, missing = 0;
  for (final f in _offlinePhotoFields) {
    final hasUrl = body[f]?.toString().isNotEmpty == true;
    final hasPath = paths[f]?.toString().isNotEmpty == true;
    if (!hasUrl && hasPath) {
      onDevice++;
    } else if (!hasUrl && !hasPath) {
      missing++;
    }
  }
  final opening = uploadNum(body['opening_volume']) ?? 0;
  final closing = uploadNum(body['closing_volume']) ?? 0;
  return OfflineUploadLine(
    queuedId: entry['queuedId']?.toString() ?? '',
    pump: body['pump_number']?.toString() ?? '',
    product: body['product_name']?.toString() ?? '',
    opening: opening,
    closing: closing,
    volume: uploadNum(body['digital_volume']) ?? meterVolume(opening, closing),
    paid: uploadNum(body['total_paid']) ?? 0,
    queuedAt: DateTime.tryParse(entry['queuedAt']?.toString() ?? '')?.toLocal(),
    photosOnDevice: onDevice,
    photosMissing: missing,
  );
}

/// The map [FuelUploadScreen] takes to edit a waiting upload.
Map<String, dynamic> offlinePrefill(Map<String, dynamic> entry) {
  final body = Map<String, dynamic>.from(entry['body'] as Map? ?? const {});
  final paths = Map<String, dynamic>.from(entry['photoPaths'] as Map? ?? const {});
  return {
    'queuedId': entry['queuedId'],
    'pumpId': body['pump_id'],
    'pumpNumber': body['pump_number'],
    'openingVolume': body['opening_volume'],
    'closingVolume': body['closing_volume'],
    'analogOpeningVolume': body['analog_opening_volume'],
    'analogClosingVolume': body['analog_closing_volume'],
    'shiftOpeningCash': body['shift_opening_cash'],
    'shiftCloseCash': body['shift_close_cash'],
    'posAmount': body['pos_amount'],
    'cashBreakdown': body['cash_breakdown'],
    'openingPhotoUrl': body['opening_photo_url'],
    'closingPhotoUrl': body['closing_photo_url'],
    'shiftOpeningCashPhotoUrl': body['shift_opening_cash_photo_url'],
    'shiftCloseCashPhotoUrl': body['shift_close_cash_photo_url'],
    'openingPhotoPath': paths['opening_photo_url'],
    'closingPhotoPath': paths['closing_photo_url'],
    'shiftOpeningCashPhotoPath': paths['shift_opening_cash_photo_url'],
    'shiftCloseCashPhotoPath': paths['shift_close_cash_photo_url'],
  };
}

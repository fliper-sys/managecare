import 'package:flutter/foundation.dart';

/// One recent pump sale on the home list.
@immutable
class FuelSaleRow {
  const FuelSaleRow({required this.ref, required this.at, required this.amount, required this.litres});
  final String ref;
  final DateTime? at;
  final double amount;
  final double litres;
}

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

DateTime? _date(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  try {
    // Firestore Timestamp, without importing Firestore here.
    final d = (v as dynamic).toDate();
    if (d is DateTime) return d;
  } catch (_) {}
  return DateTime.tryParse('$v');
}

/// First six characters of a sale id, or PENDING when it has none yet.
String shortSaleRef(Object? id) {
  final s = '${id ?? ''}';
  if (s.isEmpty) return 'PENDING';
  return s.length <= 6 ? s : s.substring(0, 6);
}

FuelSaleRow fuelSaleRowFrom(Map<String, dynamic> m) => FuelSaleRow(
      ref: shortSaleRef(m['id']),
      at: _date(m['createdAt']),
      amount: _num(m['totalAmount']),
      litres: _num(m['fuelVolume']),
    );

/// Litres with up to two decimals and no trailing zeros: 12, 12.5, 12.25.
String litresLabel(double v) {
  final t = v.toStringAsFixed(2);
  final s = t.contains('.') ? t.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : t;
  return '$s L';
}

@immutable
class FuelHomeData {
  const FuelHomeData({
    required this.businessName,
    required this.day,
    required this.amount,
    required this.litres,
    required this.transactions,
    required this.stockLitres,
    required this.fuelProducts,
    required this.pendingReview,
    required this.declined,
    required this.recent,
    required this.loading,
  });

  final String businessName;
  final DateTime day;
  final double amount;
  final double litres;
  final int transactions;
  final double stockLitres;
  final int fuelProducts;
  final int pendingReview;
  final int declined;
  final List<FuelSaleRow> recent;
  final bool loading;
}

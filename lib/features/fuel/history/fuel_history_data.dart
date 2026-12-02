import 'package:flutter/foundation.dart';

double fuelNum(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

DateTime? fuelDate(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  return DateTime.tryParse('$v');
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "12 Nov, 3:05 PM", or an empty string when there is no date.
String fuelStamp(DateTime? d) {
  if (d == null) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${_months[d.month - 1]}, $h:$m ${d.hour >= 12 ? 'PM' : 'AM'}';
}

/// "12 Nov 2026".
String fuelDay(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// Litres to three decimals, the precision pumps report in.
String fuelLitres(double v) => '${v.toStringAsFixed(3)} L';

bool _fuelText(String value) {
  final text = value.trim().toLowerCase();
  return text.contains('fuel') ||
      text == 'gas' ||
      text.contains('cooking gas') ||
      text.contains('petrol') ||
      text.contains('petroleum') ||
      text.contains('diesel') ||
      text.contains('deseal') ||
      text.contains('kerosene') ||
      text.contains('pump');
}

/// True when a sale map is a fuel sale, so the mini mart tab can leave it out.
bool isFuelSaleMap(Map<String, dynamic> data) {
  if (_fuelText('${data['category'] ?? ''}') || _fuelText('${data['order_type'] ?? ''}') || _fuelText('${data['saleType'] ?? ''}')) {
    return true;
  }
  final items = data['items'];
  if (items is! List) return false;
  return items.any((i) => i is Map && (_fuelText('${i['category'] ?? ''}') || _fuelText('${i['productName'] ?? ''}') || _fuelText('${i['name'] ?? ''}')));
}

@immutable
class PumpSaleLine {
  const PumpSaleLine({required this.id, required this.at, required this.amount, required this.litres, required this.badges});
  final String id;
  final DateTime? at;
  final double amount;
  final double litres;

  /// Stock badge summary, empty when none.
  final String badges;
}

@immutable
class MartSaleLine {
  const MartSaleLine({required this.id, required this.at, required this.amount, required this.items});
  final String id;
  final DateTime? at;
  final double amount;
  final int items;
}

@immutable
class UploadLine {
  const UploadLine({
    required this.pump,
    required this.product,
    required this.at,
    required this.operator,
    required this.soldLitres,
    required this.amount,
    this.digital,
    this.analog,
  });
  final String pump;
  final String product;
  final DateTime? at;
  final String operator;
  final double soldLitres;
  final double amount;
  final double? digital;
  final double? analog;
}

PumpSaleLine pumpSaleLine(Map<String, dynamic> m, String Function(dynamic raw) badgeSummary) => PumpSaleLine(
      id: '${m['id'] ?? ''}',
      at: fuelDate(m['createdAt']),
      amount: fuelNum(m['totalAmount']),
      litres: fuelNum(m['fuelVolume']),
      badges: badgeSummary(m['badgeAllocations'] ?? m['badge_allocations']),
    );

MartSaleLine martSaleLine(Map<String, dynamic> m) {
  final items = m['items'];
  return MartSaleLine(
    id: '${m['id'] ?? ''}',
    at: fuelDate(m['createdAt']) ?? fuelDate(m['timestamp']),
    amount: fuelNum(m['totalAmount'] ?? m['total'] ?? m['amount']),
    items: items is List ? items.length : (m['quantity'] as num?)?.toInt() ?? 0,
  );
}

UploadLine uploadLine(Map<String, dynamic> m) => UploadLine(
      pump: '${m['pumpNumber'] ?? ''}',
      product: '${m['productName'] ?? ''}',
      at: fuelDate(m['uploadedAt']) ?? fuelDate(m['createdAt']),
      operator: '${m['workerName'] ?? 'N/A'}',
      soldLitres: fuelNum(m['soldVolume']),
      amount: fuelNum(m['expectedAmount']),
      digital: m['digitalVolume'] == null ? null : fuelNum(m['digitalVolume']),
      analog: m['analogClosingVolume'] == null ? null : fuelNum(m['analogClosingVolume']),
    );

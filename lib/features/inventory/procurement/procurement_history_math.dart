/// Pure rules for the procurement history screens (all and bakery) and the
/// per-product view.
library;

import '../../../core/utils/datetime_utils.dart';

DateTime procurementTime(Map<String, dynamic> p) => parseTimestamp(p['createdAt'] ?? DateTime.now());

String _s(Object? v) => (v ?? '').toString();

/// The end day counts in full: a range ending on the 5th includes 5th 18:00.
bool inRange(DateTime at, DateTimeRange2? range) {
  if (range == null) return true;
  final end = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59, 999);
  return !at.isBefore(range.start) && !at.isAfter(end);
}

class DateTimeRange2 {
  const DateTimeRange2(this.start, this.end);
  final DateTime start, end;
}

/// All procurements: match the id or any item name. Bakery: the id, supplier,
/// baker, sales rep or invoice.
bool matchesProcurement(Map<String, dynamic> p, String query, {bool bakery = false}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (_s(p['id']).toLowerCase().contains(q)) return true;
  if (bakery) {
    return [p['supplierName'], p['bakerName'], p['salesRepName'], p['invoiceRef']].any((v) => _s(v).toLowerCase().contains(q));
  }
  final items = (p['items'] as List?) ?? const [];
  return items.any((it) => it is Map && _s(it['name']).toLowerCase().contains(q));
}

/// Filtered and newest first.
List<Map<String, dynamic>> visibleProcurements(List<Map<String, dynamic>> all, {String query = '', DateTimeRange2? range, bool bakery = false}) {
  final out = [for (final p in all) if (inRange(procurementTime(p), range) && matchesProcurement(p, query, bakery: bakery)) p];
  out.sort((a, b) => procurementTime(b).compareTo(procurementTime(a)));
  return out;
}

double _num(Object? v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0.0);

double costOf(Map<String, dynamic> p) => _num(p['totalCost']);
double qtyOf(Map<String, dynamic> p) => _num(p['totalQuantity']);

class ProcurementDay {
  ProcurementDay(this.day, this.rows);
  final DateTime day;
  final List<Map<String, dynamic>> rows;
  double get totalCost => rows.fold(0.0, (s, p) => s + costOf(p));
  double get totalQuantity => rows.fold(0.0, (s, p) => s + qtyOf(p));
}

/// Newest day first; rows inside a day newest first (input is already sorted).
List<ProcurementDay> groupByDay(List<Map<String, dynamic>> sorted) {
  final days = <DateTime, List<Map<String, dynamic>>>{};
  for (final p in sorted) {
    final t = procurementTime(p);
    days.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(p);
  }
  return [for (final e in days.entries) ProcurementDay(e.key, e.value)];
}

String createdByLabel(Map<String, dynamic> p) {
  final n = _s(p['createdByName']);
  return n.isNotEmpty ? n : _s(p['createdByEmail']);
}

/// Rows handed to the PDF export.
List<Map<String, dynamic>> pdfRows(List<Map<String, dynamic>> docs) => [
      for (final d in docs)
        {
          'id': d['id'],
          'createdAt': procurementTime(d),
          'supplierName': _s(d['supplierName']),
          'invoiceRef': _s(d['invoiceRef']),
          'totalCost': costOf(d),
          'totalQuantity': d['totalQuantity'] is num ? d['totalQuantity'] : 0,
          'bakerName': _s(d['bakerName']),
          'salesRepName': _s(d['salesRepName']),
          'items': (d['items'] as List?) ?? const [],
        },
    ];

/// Cost per kg for the bakery detail. Stock is already stored in the base
/// unit, so a kg line's `cost` is per kg. For a bag line with a known weight
/// it is the bag price over that weight; otherwise the purchase unit cost.
double costPerKg(Map<String, dynamic> item) {
  final unit = _s(item['unit']).toLowerCase();
  if (unit == 'kg' && item['cost'] != null) return _num(item['cost']);
  final purchaseUnit = _s(item['purchaseUnit']).toLowerCase();
  final bag = _num(item['bagWeightKg']);
  final unitCost = _num(item['purchaseUnitCost']);
  return purchaseUnit == 'bag' && bag > 0 ? unitCost / bag : unitCost;
}

String bakerySummary(Map<String, dynamic> p, int itemCount) {
  String or(Object? v, String d) => _s(v).isEmpty ? d : _s(v);
  return '$itemCount item${itemCount == 1 ? '' : 's'} · ${or(p['supplierName'], 'Unknown supplier')} · Baker: ${or(p['bakerName'], 'Unknown baker')} · Rep: ${or(p['salesRepName'], 'Unknown rep')}';
}

/// Sales report maths for the Retail Reports tab. Pure Dart, no providers.
library;

enum ReportPeriod { today, last7, month, custom }

class ReportRange {
  const ReportRange(this.start, this.end);

  /// Placeholder for [ReportData.empty]; one day, never shown.
  static final ReportRange emptyRange = ReportRange(DateTime(2000), DateTime(2000));

  /// Inclusive calendar days, time of day ignored.
  final DateTime start, end;

  int get days => DateTime(end.year, end.month, end.day).difference(DateTime(start.year, start.month, start.day)).inDays + 1;

  /// The same number of days immediately before this range.
  ReportRange get previous {
    final s = DateTime(start.year, start.month, start.day);
    return ReportRange(s.subtract(Duration(days: days)), s.subtract(const Duration(days: 1)));
  }

  static ReportRange of(ReportPeriod p, DateTime now, {ReportRange? custom}) {
    final today = DateTime(now.year, now.month, now.day);
    switch (p) {
      case ReportPeriod.today:
        return ReportRange(today, today);
      case ReportPeriod.last7:
        return ReportRange(today.subtract(const Duration(days: 6)), today);
      case ReportPeriod.month:
        return ReportRange(DateTime(now.year, now.month, 1), today);
      case ReportPeriod.custom:
        return custom ?? ReportRange(today.subtract(const Duration(days: 6)), today);
    }
  }
}

class Slice {
  const Slice(this.label, this.amount, this.count);
  final String label;
  final double amount;
  final int count;
}

class ProductSlice {
  const ProductSlice(this.name, this.quantity, this.revenue);
  final String name;
  final double quantity;
  final double revenue;
}

class ReportData {
  const ReportData({
    required this.range,
    required this.total,
    required this.count,
    required this.daily,
    required this.previousTotal,
    required this.payments,
    required this.stores,
    required this.products,
    required this.bestDayIndex,
  });

  final ReportRange range;
  final double total;
  final int count;

  /// One figure per day of [range], oldest first.
  final List<double> daily;
  final double previousTotal;

  /// Largest first.
  final List<Slice> payments;
  final List<Slice> stores;
  final List<ProductSlice> products;
  final int bestDayIndex;

  double get average => count == 0 ? 0 : total / count;

  /// Percent change against the previous period; 0 when there is nothing to
  /// compare with, so the screen never shows an infinite figure.
  double get deltaPercent => previousTotal <= 0 ? 0 : (total - previousTotal) / previousTotal * 100;
  bool get hasPrevious => previousTotal > 0;

  DateTime? get bestDay => count == 0 ? null : DateTime(range.start.year, range.start.month, range.start.day + bestDayIndex);

  static final empty = ReportData(
    range: ReportRange.emptyRange,
    total: 0,
    count: 0,
    daily: const [],
    previousTotal: 0,
    payments: const [],
    stores: const [],
    products: const [],
    bestDayIndex: 0,
  );

  /// Builds the report from raw sale rows covering [range] and the period
  /// before it. Only completed sales count, as on the Retail home. Field names
  /// are read in both snake_case and camelCase because the two sales APIs
  /// differ. [storeName] turns a store id into a name.
  factory ReportData.fromRows(
    List<Map<String, dynamic>> rows,
    ReportRange range, {
    String Function(String storeId)? storeName,
  }) {
    final prev = range.previous;
    final start = _day(range.start);
    final days = range.days;
    final daily = List<double>.filled(days, 0);
    var total = 0.0, previousTotal = 0.0, count = 0;
    final pay = <String, (double, int)>{};
    final store = <String, (double, int)>{};
    final prod = <String, (double, double)>{};

    for (final r in rows) {
      final status = (r['status'] ?? '').toString().toLowerCase();
      if (status.isNotEmpty && status != 'completed') continue;
      final at = _date(r['created_at'] ?? r['createdAt']);
      if (at == null) continue;
      final amount = _amount(r);
      final day = _day(at);
      if (!day.isBefore(_day(prev.start)) && !day.isAfter(_day(prev.end))) {
        previousTotal += amount;
        continue;
      }
      final i = day.difference(start).inDays;
      if (i < 0 || i >= days) continue;
      daily[i] += amount;
      total += amount;
      count++;

      final method = _method((r['payment_method'] ?? r['paymentMethod'] ?? 'Cash').toString());
      final p = pay[method] ?? (0.0, 0);
      pay[method] = (p.$1 + amount, p.$2 + 1);

      final sid = (r['store_id'] ?? r['storeId'] ?? '').toString();
      final key = sid.isEmpty ? 'unassigned' : sid;
      final s = store[key] ?? (0.0, 0);
      store[key] = (s.$1 + amount, s.$2 + 1);

      final items = r['items'];
      if (items is List) {
        for (final raw in items) {
          if (raw is! Map) continue;
          final name = (raw['name'] ?? raw['productName'] ?? raw['product_name'] ?? '').toString().trim();
          if (name.isEmpty) continue;
          final qty = _n(raw['quantity'] ?? raw['qty']);
          var rev = _n(raw['total']);
          if (rev <= 0) rev = _n(raw['unitPrice'] ?? raw['unit_price'] ?? raw['price']) * qty;
          final cur = prod[name] ?? (0.0, 0.0);
          prod[name] = (cur.$1 + qty, cur.$2 + rev);
        }
      }
    }

    var best = 0;
    for (var i = 1; i < daily.length; i++) {
      if (daily[i] > daily[best]) best = i;
    }

    List<Slice> slices(Map<String, (double, int)> m, String Function(String) label) =>
        [for (final e in m.entries) Slice(label(e.key), e.value.$1, e.value.$2)]..sort((a, b) => b.amount.compareTo(a.amount));

    return ReportData(
      range: range,
      total: total,
      count: count,
      daily: List.unmodifiable(daily),
      previousTotal: previousTotal,
      payments: slices(pay, (k) => k),
      stores: slices(store, (k) => k == 'unassigned' ? 'Unassigned' : (storeName?.call(k) ?? 'Store')),
      products: ([for (final e in prod.entries) ProductSlice(e.key, e.value.$1, e.value.$2)]..sort((a, b) => b.revenue.compareTo(a.revenue))).take(8).toList(),
      bestDayIndex: best,
    );
  }
}

/// Cash, Transfer, Card or Mixed. Anything else keeps its own text.
String _method(String raw) {
  final s = raw.trim().toLowerCase();
  if (s.isEmpty || s == 'n/a') return 'Cash';
  if (s.contains('mixed') || s.contains('split')) return 'Mixed';
  if (s.contains('transfer')) return 'Transfer';
  if (s.contains('card') || s.contains('pos')) return 'Card';
  if (s.contains('cash')) return 'Cash';
  return raw.trim()[0].toUpperCase() + raw.trim().substring(1);
}

double _n(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '')) ?? 0;
  return 0;
}

/// Same field order as `getStoreSalesBreakdown`: final, then total.
double _amount(Map<String, dynamic> r) {
  for (final k in const ['final_amount', 'finalAmount', 'total_amount', 'totalAmount']) {
    final v = _n(r[k]);
    if (v > 0) return v;
  }
  return 0;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime? _date(Object? v) {
  if (v is DateTime) return v.toLocal();
  if (v is String) return DateTime.tryParse(v)?.toLocal();
  return null;
}

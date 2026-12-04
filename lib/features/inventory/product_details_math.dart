/// Pure rules for the product details screen: matching sales and procurement
/// lines to a product, statistics, stock level and the sales CSV.
library;

import 'package:intl/intl.dart';

import 'procurement/procurement_history_math.dart' show DateTimeRange2, inRange;

class ProductRef {
  const ProductRef({required this.id, required this.name, this.barcode});
  final String id;
  final String name;
  final String? barcode;
}

double _n(Object? v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0.0);
String _s(Object? v) => (v ?? '').toString().trim().toLowerCase();

DateTime parseWhen(Object? v) {
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  if (v is String) return DateTime.tryParse(v) ?? DateTime.now();
  return DateTime.now();
}

DateTime saleTime(Map<String, dynamic> sale) => parseWhen(sale['createdAt'] ?? sale['created_at'] ?? sale['timestamp']);

/// Same matching as before: id, name, barcode or SKU equal, or one contains
/// the other for id, name and barcode.
bool saleItemMatches(Map<String, dynamic> item, ProductRef p) {
  final pid = _s(p.id), pname = _s(p.name), pbar = _s(p.barcode);
  final iid = _s(item['productId'] ?? item['product_id'] ?? item['id'] ?? item['productIdStr']);
  final iname = _s(item['productName'] ?? item['product_name'] ?? item['name']);
  final ibar = _s(item['barcode']);
  final isku = _s(item['sku']);
  final direct = {pid, pname, pbar}..remove('');
  if (direct.any({iid, iname, ibar, isku}.contains)) return true;
  bool loose(String a, String b) => a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a));
  return loose(pid, iid) || loose(pname, iname) || loose(pbar, ibar);
}

List<Map<String, dynamic>> _items(Map<String, dynamic> sale) => [for (final i in (sale['items'] as List?) ?? const []) if (i is Map) Map<String, dynamic>.from(i)];

bool saleContains(Map<String, dynamic> sale, ProductRef p) => _items(sale).any((i) => saleItemMatches(i, p));

num _qty(Map<String, dynamic> i) => _n(i['quantity'] ?? i['qty'] ?? i['quantitySold']);

double saleQuantity(Map<String, dynamic> sale, ProductRef p) => _items(sale).where((i) => saleItemMatches(i, p)).fold(0.0, (s, i) => s + _qty(i));

double _lineRevenue(Map<String, dynamic> i) {
  final t = i['total'] ?? i['amount'];
  if (t != null) return _n(t);
  return _qty(i) * _n(i['unitPrice'] ?? i['price'] ?? i['sellingPrice']);
}

double _lineCost(Map<String, dynamic> i) {
  final c = i['cost'] ?? i['unitCost'];
  if (c == null) return 0;
  // `cost` has been a line total here; `unitCost` is per unit.
  return i['cost'] != null ? _n(i['cost']) : _qty(i) * _n(i['unitCost']);
}

/// Matching sales only, newest first.
List<Map<String, dynamic>> productSales(List<Map<String, dynamic>> all, ProductRef p) {
  final out = [for (final s in all) if (saleContains(s, p)) s];
  out.sort((a, b) => saleTime(b).compareTo(saleTime(a)));
  return out;
}

class SalesStats {
  const SalesStats({this.units = 0, this.revenue = 0, this.cost = 0, this.records = 0});
  final double units, revenue, cost;
  final int records;
  double get margin => revenue > 0 ? (revenue - cost) / revenue * 100 : 0;
}

SalesStats salesStats(List<Map<String, dynamic>> sales, ProductRef p, DateTimeRange2? range) {
  final rel = [for (final s in sales) if (inRange(saleTime(s), range)) s];
  var units = 0.0, rev = 0.0, cost = 0.0;
  for (final s in rel) {
    for (final i in _items(s).where((i) => saleItemMatches(i, p))) {
      units += _qty(i);
      rev += _lineRevenue(i);
      cost += _lineCost(i);
    }
  }
  return SalesStats(units: units, revenue: rev, cost: cost, records: rel.length);
}

List<Map<String, dynamic>> salesInRange(List<Map<String, dynamic>> sales, DateTimeRange2? range) => [for (final s in sales) if (inRange(saleTime(s), range)) s];

String _csv(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';

String salesCsv(List<Map<String, dynamic>> sales, ProductRef p) {
  final b = StringBuffer()..writeln('Sale ID,Date,Product,Quantity,Unit Price,Line Total,Payment Method,Receipt Number');
  final f = DateFormat('yyyy-MM-dd HH:mm:ss');
  for (final s in sales) {
    for (final i in _items(s).where((i) => saleItemMatches(i, p))) {
      b.writeln([
        _csv(s['id']),
        _csv(f.format(saleTime(s))),
        _csv(p.name),
        _csv(i['quantity'] ?? i['qty'] ?? i['quantitySold'] ?? 0),
        _csv(i['unitPrice'] ?? i['price'] ?? i['sellingPrice'] ?? 0),
        _csv(i['total'] ?? i['amount'] ?? 0),
        _csv(s['paymentMethod'] ?? s['payment_method']),
        _csv(s['receiptNumber']),
      ].join(','));
    }
  }
  return b.toString();
}

String csvFileName(String productName) => '${productName.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')}_sales_history.csv';

/// A procurement line belongs to the product when its id equals or contains
/// (either way round) the product id.
bool procurementItemMatches(Map item, String productId) {
  final id = item['productId'] ?? item['product_id'] ?? item['id'];
  if (id == productId) return true;
  return id is String && productId.isNotEmpty && (id.contains(productId) || productId.contains(id));
}

Map<String, dynamic>? productLine(Map<String, dynamic> procurement, String productId) {
  for (final i in (procurement['items'] as List?) ?? const []) {
    if (i is Map && procurementItemMatches(i, productId)) return Map<String, dynamic>.from(i);
  }
  return null;
}

List<Map<String, dynamic>> productProcurements(List<Map<String, dynamic>> all, String productId) {
  final out = [for (final p in all) if (productLine(p, productId) != null) p];
  out.sort((a, b) => parseWhen(b['createdAt'] ?? b['timestamp']).compareTo(parseWhen(a['createdAt'] ?? a['timestamp'])));
  return out;
}

double lineCostOf(Map<String, dynamic> i) {
  final t = i['total'] ?? i['purchaseTotal'];
  if (t != null) return _n(t);
  if (i['cost'] != null && i['quantity'] == null) return _n(i['cost']);
  return _n(i['quantity']) * _n(i['cost'] ?? i['unitCost']);
}

class ProcurementStats {
  const ProcurementStats({this.units = 0, this.cost = 0, this.pending = 0});
  final double units, cost;
  final int pending;
}

ProcurementStats procurementStats(List<Map<String, dynamic>> all, String productId) {
  var units = 0.0, cost = 0.0;
  var pending = 0;
  for (final p in all) {
    final line = productLine(p, productId);
    if (line == null) continue;
    units += _n(line['quantity'] ?? line['qty']);
    cost += lineCostOf(line);
    if (p['status'] == 'pending') pending++;
  }
  return ProcurementStats(units: units, cost: cost, pending: pending);
}

enum StockLevel { ok, low, out }

StockLevel stockLevel(num stock) => stock > 10 ? StockLevel.ok : (stock > 0 ? StockLevel.low : StockLevel.out);

/// Margin on the selling price; zero when there is no price.
double profitMargin(num price, num cost) => price > 0 ? (price - cost) / price * 100 : 0;

String shortSaleId(Object? id) {
  final s = (id ?? '').toString();
  return (s.length <= 8 ? s : s.substring(0, 8)).toUpperCase();
}

/// Pure rules for the procurement screen. The conversions themselves still
/// come from `inventory_utils.dart` so the numbers match the old screen.
library;

import '../../../core/utils/inventory_utils.dart';
import '../../../core/utils/search_utils.dart';

String procurementCategory(Object? raw) {
  final c = (raw ?? 'Uncategorized').toString().trim();
  return c.isEmpty ? 'Uncategorized' : c;
}

/// Inventory rows as procurement products (the old field aliases).
List<Map<String, dynamic>> procurementProducts(Iterable<Map<String, dynamic>> rows) => [
      for (final row in rows)
        {
          ...row,
          'id': row['id'],
          'name': row['name'],
          'price': row['unit_price'],
          'cost': row['cost_price'],
          'quantity': row['quantity'],
          'category': procurementCategory(row['category']),
          'sku': row['sku'],
          'barcode': row['barcode'],
        },
    ];

/// Categories present, sorted, with All first.
List<String> procurementCategories(Iterable<Map<String, dynamic>> products) {
  final cats = <String>{};
  for (final p in products) {
    final c = (p['category'] ?? 'Uncategorized').toString().trim();
    if (c.isNotEmpty) cats.add(c);
  }
  return ['All', ...cats.toList()..sort()];
}

/// Search (name, barcode, SKU) ranked by relevance, then the category filter.
List<Map<String, dynamic>> filterProcurement(List<Map<String, dynamic>> products, {String query = '', String? category}) {
  final q = query.trim();
  final base = q.isEmpty
      ? List<Map<String, dynamic>>.of(products)
      : products.where((p) {
          final name = (p['name'] ?? '').toString();
          final sku = (p['sku'] ?? '').toString();
          final barcode = (p['barcode'] ?? '').toString();
          return SearchUtils.matchesSearchQuery(name, barcode.isNotEmpty ? barcode : null, q) || SearchUtils.matchesSearchQuery(sku, null, q);
        }).toList();
  if (q.isNotEmpty) {
    double score(Map<String, dynamic> p) {
      final barcode = (p['barcode'] ?? '').toString();
      return SearchUtils.calculateRelevanceScore((p['name'] ?? '').toString(), barcode.isNotEmpty ? barcode : null, q).toDouble();
    }

    base.sort((a, b) => score(b).compareTo(score(a)));
  }
  if (category == null || category == 'All') return base;
  final want = category.toLowerCase().trim();
  return [for (final p in base) if ((p['category'] ?? 'Uncategorized').toString().toLowerCase().trim() == want) p];
}

/// Pharmacy drugs are listed once, by name, behind the inventory rows.
List<Map<String, dynamic>> mergePharmacy(List<Map<String, dynamic>> products, Iterable<({String id, String name, double price, num stock})> drugs) {
  final out = [...products];
  final have = {for (final p in products) (p['name'] ?? '').toString().toLowerCase()};
  for (final d in drugs) {
    if (!have.contains(d.name.toLowerCase())) {
      out.add({'id': 'pharmacy_${d.id}', 'name': d.name, 'price': d.price, 'quantity': d.stock, 'category': 'Pharmacy', 'emoji': '💊'});
    }
  }
  return out;
}

bool isPharmacyType(String type) {
  final n = type.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  return n == 'pharmacy' || n == 'drugstore';
}

DateTime? coerceExpiry(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is String && v.trim().isNotEmpty) return DateTime.tryParse(v.trim());
  return null;
}

/// One line the owner is buying.
class ProcurementLine {
  ProcurementLine({required this.product, this.quantity = 1, required this.cost, required this.unit, this.batchLabel = '', this.expiry, this.bagWeightKg = 0});
  final Map<String, dynamic> product;
  num quantity;
  double cost;
  String unit;
  String batchLabel;
  DateTime? expiry;
  double bagWeightKg;

  double get total => quantity.toDouble() * cost;
}

/// A newly selected product: 1 unit at its cost (or price), in its own unit.
ProcurementLine defaultLine(Map<String, dynamic> product) => ProcurementLine(
      product: product,
      cost: ((product['cost'] ?? product['price'] ?? 0) as num).toDouble(),
      unit: canonicalizeInventoryUnit(product['unit']?.toString()),
      bagWeightKg: (product['bagWeightKg'] as num?)?.toDouble() ?? 0.0,
    );

double linesTotal(Iterable<ProcurementLine> lines) => lines.fold(0.0, (s, l) => s + l.total);

/// What the batch record receives for each line: the quantity and cost
/// converted to the product's own unit, plus the purchase as entered.
List<Map<String, dynamic>> batchItems(Iterable<ProcurementLine> lines) => [
      for (final l in lines)
        () {
          final prod = l.product;
          final selected = canonicalizeInventoryUnit(l.unit.isNotEmpty ? l.unit : (prod['unit'] ?? '').toString());
          final base = canonicalizeInventoryUnit((prod['unit'] ?? '').toString());
          final normalizedQty = normalizeProcurementQuantity(l.quantity, selected, base.isNotEmpty ? base : selected, bagWeightKg: l.bagWeightKg);
          final lineTotal = l.quantity.toDouble() * l.cost;
          final normalizedCost = normalizedQty == 0 ? l.cost : lineTotal / normalizedQty.toDouble();
          final raw = (prod['id'] ?? '').toString();
          return <String, dynamic>{
            'productId': raw.startsWith('pharmacy_') ? raw.substring('pharmacy_'.length) : raw,
            'name': prod['name'] ?? '',
            'quantity': normalizedQty,
            'unit': base.isNotEmpty ? base : selected,
            'cost': normalizedCost,
            'purchaseQuantity': l.quantity,
            'purchaseUnit': selected,
            'purchaseUnitCost': l.cost,
            'purchaseTotal': lineTotal,
            'batchLabel': l.batchLabel.trim(),
            'expiryDate': l.expiry,
          };
        }(),
    ];

double _d(Object? v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0.0);

double batchTotalCost(List<Map<String, dynamic>> items) => items.fold(0.0, (s, i) => s + _d(i['purchaseTotal'] ?? i['total'] ?? 0));
double batchTotalQuantity(List<Map<String, dynamic>> items) => items.fold(0.0, (s, i) => s + _d(i['purchaseQuantity'] ?? i['quantity'] ?? 0));

/// First non-empty of: the owner's profile email, the business email, then
/// the signed-in user's email when they are the owner.
String resolveOwnerEmail({String profileEmail = '', String businessEmail = '', String userEmail = '', required bool userIsOwner}) {
  var e = profileEmail.trim();
  if (e.isEmpty) e = businessEmail.trim();
  if (e.isEmpty && userIsOwner) e = userEmail.trim();
  return e;
}

bool isBakerWorker(Map<String, dynamic> w) {
  final roles = (w['roles'] as List?)?.map((e) => e.toString().toLowerCase()).toList() ?? const <String>[];
  final role = (w['role'] ?? w['position'] ?? '').toString().toLowerCase();
  return roles.any((r) => r.contains('baker')) || role.contains('baker') || role.contains('pastry');
}

bool isSalesRepWorker(Map<String, dynamic> w) {
  final roles = (w['roles'] as List?)?.map((e) => e.toString().toLowerCase()).toList() ?? const <String>[];
  final role = (w['role'] ?? w['position'] ?? '').toString().toLowerCase();
  return roles.any((r) => r.contains('sales')) || role.contains('sales') || role.contains('rep');
}

String workerName(Map<String, dynamic> w) => (w['name'] ?? w['fullName'] ?? '').toString();

/// The conversion notes the item sheet shows under the unit picker.
({bool tonToKg, bool convertCost}) unitNotes({required String selected, required String base}) => (tonToKg: selected == 'ton' && base == 'kg', convertCost: selected != base && base.isNotEmpty);

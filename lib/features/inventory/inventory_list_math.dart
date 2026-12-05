import '../../core/utils/search_utils.dart';

double _n(Object? v, [double d = 0]) {
  if (v == null) return d;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().replaceAll(',', '').trim()) ?? d;
}

/// One inventory row reduced to what the list needs. [raw] is kept so the
/// actions (edit, delete, distributor price) get the full record.
class InvItem {
  const InvItem(
      {required this.id,
      required this.name,
      required this.sku,
      required this.barcode,
      required this.category,
      required this.emoji,
      required this.quantity,
      required this.min,
      required this.price,
      required this.isIngredient,
      required this.raw});
  final String id, name, sku, barcode, category, emoji;
  final double quantity, min, price;
  final bool isIngredient;
  final Map<String, dynamic> raw;
  bool get isPharmacy =>
      category.toLowerCase() == 'pharmacy' || id.startsWith('pharmacy_');
}

bool isIngredientRow(Map<String, dynamic> m) {
  final flag = m['isIngredient'] == true || m['isIngredient'] == 'true';
  return flag ||
      (m['category'] ?? '').toString().toLowerCase().contains('ingredient');
}

InvItem invItem(Map<String, dynamic> m) => InvItem(
      id: (m['id'] ?? '').toString(),
      name: (m['name'] ?? 'Unnamed').toString(),
      sku: (m['sku'] ?? '').toString(),
      barcode: (m['barcode'] ?? '').toString(),
      category: (m['category'] ?? 'All').toString(),
      emoji: (m['emoji'] ?? '📦').toString(),
      quantity: _n(m['quantity']),
      min: _n(m['min_stock_level'], 10),
      price: _n(m['unit_price']),
      isIngredient: isIngredientRow(m),
      raw: m,
    );

enum InvStatus { ok, low, out }

/// Zero is out; at or under the item's own minimum is low (the old rule).
InvStatus invStatus(double quantity, double min) => quantity <= 0
    ? InvStatus.out
    : (quantity <= min ? InvStatus.low : InvStatus.ok);

String invQty(double q) => q == q.roundToDouble()
    ? q.toStringAsFixed(0)
    : q.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

enum InvSort { name, price, stock }

List<InvItem> sortInv(Iterable<InvItem> items, InvSort by) {
  final l = items.toList();
  switch (by) {
    case InvSort.price:
      l.sort((a, b) => b.price.compareTo(a.price));
    case InvSort.stock:
      l.sort((a, b) => b.quantity.compareTo(a.quantity));
    case InvSort.name:
      l.sort((a, b) => a.name.compareTo(b.name));
  }
  return l;
}

/// Bakeries keep ingredients out of the product list unless asked for.
bool hidesIngredients({required bool bakery, required bool ingredientsOnly}) =>
    bakery && !ingredientsOnly;

List<InvItem> filterInv(
  Iterable<InvItem> items, {
  String query = '',
  String category = 'All',
  InvStatus? status,
  bool ingredientsOnly = false,
  bool hideIngredients = false,
}) {
  return [
    for (final i in items)
      if (!(hideIngredients && i.isIngredient) &&
          (!ingredientsOnly || i.isIngredient) &&
          (category == 'All'
              ? true
              : category == 'Ingredient'
                  ? i.isIngredient
                  : !i.isIngredient && i.category == category) &&
          (status == null || invStatus(i.quantity, i.min) == status) &&
          (query.isEmpty ||
              SearchUtils.matchesSearchQuery(
                  i.name, i.barcode.isNotEmpty ? i.barcode : null, query) ||
              SearchUtils.matchesSearchQuery(i.sku, null, query)))
        i,
  ];
}

/// Fixed categories plus any the data uses, in first-seen order.
List<String> invCategories(Iterable<InvItem> items) {
  const base = [
    'All',
    'Electronics',
    'Clothing',
    'Food',
    'Beverages',
    'Accessories',
    'Ingredient'
  ];
  final out = [...base];
  for (final i in items) {
    if (i.category.isNotEmpty && !out.contains(i.category)) out.add(i.category);
  }
  return out;
}

class InvCounts {
  const InvCounts(this.total, this.low, this.out);
  final int total, low, out;
}

InvCounts invCounts(Iterable<InvItem> items) {
  var total = 0, low = 0, out = 0;
  for (final i in items) {
    total++;
    switch (invStatus(i.quantity, i.min)) {
      case InvStatus.low:
        low++;
      case InvStatus.out:
        out++;
      case InvStatus.ok:
        break;
    }
  }
  return InvCounts(total, low, out);
}

/// Export what is on screen when any filter is active, else everything.
List<Map<String, dynamic>> exportRows(
        {required List<InvItem> all,
        required List<InvItem> shown,
        required bool filtered}) =>
    [for (final i in filtered ? shown : all) i.raw];

class DistributorEntry {
  const DistributorEntry({this.discount = 0, this.price, this.error});
  final double discount;
  final double? price;
  final String? error;
}

/// Same checks, in the same order, as the old distributor discount dialog.
DistributorEntry parseDistributor(String discountText, String priceText) {
  final discount = double.tryParse(discountText.trim()) ?? 0;
  final priceTrim = priceText.trim();
  final price =
      priceTrim.isEmpty ? null : double.tryParse(priceTrim.replaceAll(',', ''));
  if (discount < 0 || discount > 100)
    return DistributorEntry(
        discount: discount,
        price: price,
        error: 'Discount must be between 0% and 100%');
  if (priceTrim.isNotEmpty && price == null)
    return DistributorEntry(
        discount: discount,
        price: price,
        error: 'Enter a valid discount price');
  if (price != null && price < 0)
    return DistributorEntry(
        discount: discount,
        price: price,
        error: 'Discount price cannot be negative');
  return DistributorEntry(discount: discount, price: price);
}

/// Existing distributor values on a row, camelCase or snake_case.
({double discount, double? price}) distributorOf(Map<String, dynamic> m) => (
      discount: double.tryParse((m['distributorDiscountPercent'] ??
                  m['distributor_discount_percent'] ??
                  '0')
              .toString()) ??
          0,
      price: double.tryParse(
          (m['distributorPrice'] ?? m['distributor_price'] ?? '').toString()),
    );

bool isBakeryType(String? type) {
  final t = (type ?? '').toLowerCase();
  return t == 'bakery' || t == 'bakeryshop' || t == 'bakeshop';
}

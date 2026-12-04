/// Pure rules for the add and edit product forms.
library;

const inventoryCategories = ['Bread', 'Pastry', 'Cake', 'Snacks', 'Ingredient', 'Packaging', 'Electronics', 'Clothing', 'Food', 'Beverages', 'Accessories', 'Fuel', 'Cosmetics', 'Device', 'Other'];

/// Days a bakery category stays good, or null for categories with no rule.
int? bakeryShelfLifeDays(String category) => switch (category) {
      'Bread' => 2,
      'Pastry' || 'Snacks' => 1,
      'Cake' => 3,
      'Ingredient' => 90,
      'Packaging' => 365,
      _ => null,
    };

/// What a bakery category fills in for the cashier.
class BakeryDefaults {
  const BakeryDefaults({required this.unit, required this.trackExpiry, required this.expiry, required this.emoji});
  final String unit;
  final bool trackExpiry;
  final DateTime expiry;

  /// Only used when the emoji box is empty or still the default box icon.
  final String emoji;
}

BakeryDefaults bakeryDefaults(String category, DateTime now) => BakeryDefaults(
      unit: category == 'Ingredient' ? 'kg' : 'pcs',
      trackExpiry: category != 'Packaging',
      expiry: now.add(Duration(days: bakeryShelfLifeDays(category) ?? 7)),
      emoji: category == 'Ingredient'
          ? 'flour'
          : category == 'Cake'
              ? 'cake'
              : category == 'Pastry'
                  ? 'pie'
                  : 'bread',
    );

double? _num(String s) => double.tryParse(s.trim().replaceAll(',', ''));

/// Whole numbers stay ints so the payload matches what the server already gets.
num quantityValue(String text) {
  final v = _num(text) ?? 0;
  return v == v.roundToDouble() ? v.toInt() : v;
}

String? requiredText(String? v, String message) => (v == null || v.trim().isEmpty) ? message : null;

/// Required non-negative amount.
String? requiredAmount(String? v, {String required = 'Required', String invalid = 'Please enter a valid positive number'}) {
  if (v == null || v.trim().isEmpty) return required;
  final n = _num(v);
  return (n == null || n < 0) ? invalid : null;
}

/// Optional non-negative amount.
String? optionalAmount(String? v, {String invalid = 'Please enter a valid positive number or leave empty'}) {
  if (v == null || v.trim().isEmpty) return null;
  final n = _num(v);
  return (n == null || n < 0) ? invalid : null;
}

String? optionalNumber(String? v) => (v == null || v.trim().isEmpty || double.tryParse(v.trim()) != null) ? null : 'Please enter a valid number';

String? requiredNumber(String? v, String required) {
  if (v == null || v.trim().isEmpty) return required;
  return double.tryParse(v.trim()) == null ? 'Please enter a valid number' : null;
}

String? multiplierError(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  final n = double.tryParse(v.trim());
  return (n == null || n <= 0) ? 'Enter a valid multiplier' : null;
}

class NewProduct {
  const NewProduct({
    required this.businessId,
    this.storeId,
    required this.name,
    required this.sku,
    required this.barcode,
    required this.description,
    required this.category,
    required this.price,
    required this.cost,
    required this.quantity,
    required this.unit,
    required this.minStock,
    required this.expiry,
    required this.trackExpiry,
    required this.emoji,
    required this.bagWeight,
    required this.bakery,
    required this.batchStamp,
    this.imageUrl,
  });
  final String businessId, name, sku, barcode, description, category, unit, emoji;
  final String? storeId, imageUrl;
  final String price, cost, quantity, minStock, bagWeight;
  final DateTime? expiry;
  final bool trackExpiry, bakery;
  final int batchStamp;
}

/// The add body, field for field what the old form sent.
Map<String, dynamic> addPayload(NewProduct p) {
  final shelf = p.bakery ? bakeryShelfLifeDays(p.category) : null;
  return {
    'businessId': p.businessId,
    if (p.storeId != null && p.storeId!.isNotEmpty) 'storeId': p.storeId,
    'name': p.name.trim(),
    'sku': p.sku.trim(),
    'barcode': p.barcode.trim(),
    'description': p.description.trim(),
    'category': p.category,
    'price': p.category == 'Ingredient' ? 0.0 : (_num(p.price) ?? 0.0),
    'cost': _num(p.cost) ?? 0.0,
    'quantity': quantityValue(p.quantity),
    'unit': p.unit,
    'minStockLevel': int.tryParse(p.minStock.trim()) ?? 10,
    'expiryDate': p.expiry?.toIso8601String(),
    'metadata': {
      if (p.category == 'Ingredient') 'isIngredient': true,
      'trackExpiry': p.trackExpiry,
      if (p.bakery) 'businessSection': 'bakery',
      if (shelf != null) 'shelfLifeDays': shelf,
      if (p.bakery) 'batchLabel': '${p.category}_${p.batchStamp}',
      'emoji': p.emoji.isEmpty ? '📦' : p.emoji,
      if (p.unit == 'bag') 'bagWeightKg': _num(p.bagWeight) ?? 0.0,
      if (p.imageUrl != null && p.imageUrl!.isNotEmpty) 'imageUrl': p.imageUrl,
    },
  };
}

class EditedProduct {
  const EditedProduct({
    required this.businessId,
    required this.name,
    required this.sku,
    required this.category,
    required this.quantity,
    required this.minStock,
    required this.reorderLevel,
    required this.price,
    required this.cost,
    required this.unit,
    required this.barcode,
    required this.expiry,
    required this.wholesale,
    required this.saleUnit,
    required this.multiplier,
    required this.bagWeight,
    required this.imageUrl,
    required this.emoji,
    required this.batchLabel,
    required this.trackExpiry,
  });
  final String businessId, name, sku, category, quantity, minStock, reorderLevel, price, cost, unit, barcode, wholesale, multiplier, bagWeight, imageUrl, emoji, batchLabel;
  final String? saleUnit;
  final DateTime? expiry;
  final bool trackExpiry;
}

double _price(String s) => s.trim().isEmpty ? 0.0 : (double.tryParse(s.trim()) ?? 0.0);

/// The edit body, field for field what the old form sent.
Map<String, dynamic> editPayload(EditedProduct p) => {
      'name': p.name.trim(),
      'sku': p.sku.trim(),
      'category': p.category.trim(),
      'quantity': double.tryParse(p.quantity.trim()) ?? 0,
      'minStockLevel': double.tryParse(p.minStock.trim()) ?? double.tryParse(p.reorderLevel.trim()) ?? 0,
      'unitPrice': _price(p.price),
      'cost': _price(p.cost),
      'unit': p.unit.trim(),
      'barcode': p.barcode.trim(),
      'expiryDate': p.expiry?.toIso8601String(),
      'businessId': p.businessId,
      'metadata': {
        'wholesalePrice': _price(p.wholesale),
        'saleUnit': p.saleUnit ?? p.unit.trim(),
        'saleUnitMultiplier': double.tryParse(p.multiplier.trim()) ?? 1.0,
        'bagWeightKg': double.tryParse(p.bagWeight.trim()) ?? 0.0,
        'imageUrl': p.imageUrl.trim(),
        'emoji': p.emoji.trim(),
        'batchLabel': p.batchLabel.trim(),
        'trackExpiry': p.trackExpiry,
      },
    };

/// Fields that changed, for the history entry: `{key: {from, to}}`.
Map<String, dynamic> diffChanges(Map<String, dynamic>? original, Map<String, dynamic> updated) {
  final changes = <String, dynamic>{};
  if (original == null) return changes;
  for (final key in updated.keys) {
    final oldVal = original[key];
    final newVal = updated[key];
    if (oldVal == null && newVal != null) {
      changes[key] = {'from': oldVal, 'to': newVal};
    } else if (oldVal != null && oldVal.toString() != (newVal ?? '').toString()) {
      changes[key] = {'from': oldVal, 'to': newVal};
    }
  }
  return changes;
}

/// Shows 5 Jan 2027 rather than 5/1/2027, which reads as two dates.
String expiryLabel(DateTime? d) {
  if (d == null) return 'Select expiry date';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

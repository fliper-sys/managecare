/// Pure rules for the retail add and edit product form. They match the old
/// `AddProductScreen`: name, price and stock are required, retail needs a
/// store, optional numbers fall back the same way.
library;

/// Shelf life in days for a bakery category, null for anything else.
const bakeryShelfLife = <String, int>{
  'Bread': 2,
  'Pastry': 1,
  'Cake': 3,
  'Snacks': 1,
  'Ingredient': 90,
  'Packaging': 365,
};

double? parseNumber(String s) {
  final t = s.trim().replaceAll(',', '');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

/// Business types that must pick a store when saving a product.
bool requiresStore(String businessType) {
  final n = businessType.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  return n == 'retail' || n == 'supermarket' || n == 'grocery' || n == 'minimart';
}

bool isBakeryType(String businessType) {
  final n = businessType.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  return n == 'bakery' || n == 'bakeryshop' || n == 'bakeshop';
}

/// Error per field key (`name`, `price`, `stock`, `store`, optional numbers);
/// empty means the form is good to save.
Map<String, String> validateProduct({
  required String name,
  required String price,
  required String stock,
  String cost = '',
  String wholesale = '',
  String distributor = '',
  String discount = '',
  String multiplier = '1',
  bool storeRequired = false,
  bool storeChosen = true,
}) {
  final e = <String, String>{};
  if (name.trim().isEmpty) e['name'] = 'Name is required';
  if (price.trim().isEmpty) {
    e['price'] = 'Price is required';
  } else if (parseNumber(price) == null || parseNumber(price)! < 0) {
    e['price'] = 'Enter a valid price';
  }
  if (stock.trim().isEmpty) {
    e['stock'] = 'Stock is required';
  } else if (parseNumber(stock) == null || parseNumber(stock)! < 0) {
    e['stock'] = 'Enter a valid quantity';
  }
  void optional(String key, String v, String msg) {
    if (v.trim().isNotEmpty && (parseNumber(v) == null || parseNumber(v)! < 0)) e[key] = msg;
  }

  optional('cost', cost, 'Enter a valid cost');
  optional('wholesale', wholesale, 'Enter a valid price');
  optional('distributor', distributor, 'Enter a valid price');
  optional('discount', discount, 'Enter a valid percent');
  if (e['discount'] == null && discount.trim().isNotEmpty && parseNumber(discount)! > 100) e['discount'] = 'Percent cannot exceed 100';
  if (multiplier.trim().isNotEmpty && (parseNumber(multiplier) == null || parseNumber(multiplier)! <= 0)) e['multiplier'] = 'Must be more than 0';
  if (storeRequired && !storeChosen) e['store'] = 'Please select a store';
  return e;
}

/// What picking a bakery category fills in.
({String unit, DateTime expiry, String batch}) bakeryFill(String category, DateTime now, String currentBatch) => (
      unit: category == 'Ingredient' ? 'kg' : 'pcs',
      expiry: now.add(Duration(days: bakeryShelfLife[category] ?? 1)),
      batch: currentBatch.trim().isEmpty ? '$category ${now.day}/${now.month}' : currentBatch,
    );

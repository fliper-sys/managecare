import 'package:flutter/foundation.dart';

bool _fuelWord(String v) {
  final n = v.trim().toLowerCase();
  return n.contains('fuel') || n.contains('petroleum') || n.contains('petrol') || n.contains('diesel') || n.contains('kerosene') || n.contains('gas');
}

/// Fuel product test used by the stock screen: category, name and unit are
/// read together, as the old screen did.
bool isFuelStockItem({required String category, required String name, required String unit}) => _fuelWord([category, name, unit].join(' '));

const fuelCategories = ['fuel', 'petrol', 'diesel', 'kerosene', 'petroleum', 'gas'];
const fuelUnits = {'L': 'Litres (L)', 'cyl': 'Cylinder', 'gal': 'Gallons (gal)', 'drum': 'Drum', 'kg': 'Kilogram (kg)'};

String fuelCategoryLabel(String c) => c.isEmpty ? c : c[0].toUpperCase() + c.substring(1);

/// Stock after an update: add to what is there, or set it outright.
double nextFuelStock({required double current, required double entered, required bool add}) => add ? current + entered : entered;

/// The quantity change that goes into history.
double fuelStockDelta({required double current, required double entered, required bool add}) => add ? entered : entered - current;

@immutable
class FuelStockTotals {
  const FuelStockTotals({required this.products, required this.stock, required this.costValue});
  final int products;
  final double stock;

  /// Stock at cost price.
  final double costValue;
}

FuelStockTotals fuelStockTotals(Iterable<({double stock, double cost})> items) {
  var n = 0;
  var s = 0.0;
  var v = 0.0;
  for (final i in items) {
    n++;
    s += i.stock;
    v += i.stock * i.cost;
  }
  return FuelStockTotals(products: n, stock: s, costValue: v);
}

/// Why a new fuel product cannot be saved yet, or null.
String? newFuelBlocker({required String name, required double? price, required double? stock}) {
  if (name.trim().isEmpty || price == null || price <= 0) return 'Enter a valid name and price';
  if (stock != null && stock < 0) return 'Opening stock cannot be negative';
  return null;
}

/// Why a stock update cannot be saved yet, or null.
String? fuelUpdateBlocker({required double? quantity}) => (quantity == null || quantity < 0) ? 'Enter a valid quantity' : null;

/// Plain wording for a stored history action.
String fuelActionLabel(String raw) {
  switch (raw) {
    case 'add_product':
      return 'Product added';
    case 'add_stock':
      return 'Stock added';
    case 'set_stock':
      return 'Stock set';
    case 'stock_change':
    case '':
      return 'Stock changed';
  }
  final t = raw.replaceAll('_', ' ');
  return t[0].toUpperCase() + t.substring(1);
}

/// A signed quantity: "+12.50" or "-3.00".
String signedQty(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}';

/// Live stock shown in the catalogue while a cart is being built. Stock on
/// hand does not change until checkout; what the person needs to see is what
/// is still free after this cart.
library;

enum StockLevel { ok, low, none }

/// Units still free: stock on hand minus what the cart holds, never below 0.
double remainingStock(double stock, double inCart) {
  final r = stock - inCart;
  return r < 0 ? 0 : r;
}

/// [lowAt] is the same threshold the old catalogue used for "low".
StockLevel stockLevel(double remaining, {double lowAt = 10}) {
  if (remaining <= 0) return StockLevel.none;
  return remaining < lowAt ? StockLevel.low : StockLevel.ok;
}

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// "12 left", "2.5 kg left", or "None left" / "Sold out".
String stockLabel(double remaining, {String unit = '', bool onHand = true}) {
  if (remaining <= 0) return onHand ? 'None left' : 'Sold out';
  final u = unit.trim();
  return u.isEmpty ? '${_num(remaining)} left' : '${_num(remaining)} $u left';
}

/// How the catalogue lays items out.
enum CatalogueLayout { list, grid }

CatalogueLayout layoutFromName(String? name) => name == 'grid' ? CatalogueLayout.grid : CatalogueLayout.list;

/// How many grid columns fit: tiles are about 170 wide, between 2 and 5.
int gridColumns(double width) {
  final n = (width / 170).floor();
  return n < 2 ? 2 : (n > 5 ? 5 : n);
}

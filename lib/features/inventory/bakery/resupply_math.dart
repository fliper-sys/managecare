/// Pure rules for bakery resupply: which items can be issued, the cart, and
/// what is sent.
library;

double _n(Object? v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0.0);

bool isIngredientItem(Map<String, dynamic> item) {
  final flag = item['isIngredient'] == true || item['isIngredient'] == 'true';
  return flag || (item['category'] ?? '').toString().toLowerCase().contains('ingredient');
}

double availableOf(Map<String, dynamic> item) => _n(item['quantity'] ?? item['stock']);

List<Map<String, dynamic>> searchIngredients(List<Map<String, dynamic>> all, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  return [for (final i in all) if ((i['name'] ?? '').toString().toLowerCase().contains(q) || (i['sku'] ?? '').toString().toLowerCase().contains(q)) i];
}

class CartLine {
  CartLine(this.item, this.quantity);
  final Map<String, dynamic> item;
  double quantity;
}

enum AddCheck { ok, invalid, exceeds }

/// The quantity must be above zero, and what is already in the cart plus the
/// new quantity must not pass the stock on hand.
AddCheck checkAdd({required double available, required double inCart, required double quantity}) {
  if (quantity <= 0) return AddCheck.invalid;
  if (inCart + quantity > available) return AddCheck.exceeds;
  return AddCheck.ok;
}

void addToCart(Map<String, CartLine> cart, Map<String, dynamic> item, double quantity) {
  final id = (item['id'] ?? '').toString();
  if (id.isEmpty) return;
  final existing = cart[id];
  if (existing != null) {
    existing.quantity += quantity;
  } else {
    cart[id] = CartLine(item, quantity);
  }
}

double inCart(Map<String, CartLine> cart, Map<String, dynamic> item) => cart[(item['id'] ?? '').toString()]?.quantity ?? 0;

/// Bakers and pastry staff.
List<Map<String, dynamic>> bakeryWorkers(List<Map<String, dynamic>> workers) => [
      for (final w in workers)
        if (() {
          final role = (w['role'] ?? w['roles'] ?? '').toString().toLowerCase();
          return role.contains('baker') || role.contains('pastry');
        }())
          w,
    ];

String workerLabel(Map<String, dynamic> w) => (w['name'] ?? w['fullName'] ?? '').toString();

List<Map<String, dynamic>> resupplyItems(Iterable<CartLine> cart) => [for (final l in cart) {'inventoryId': l.item['id'], 'quantity': l.quantity}];

String assignmentDate(Object? createdAt) {
  final d = createdAt is DateTime ? createdAt : (createdAt is String ? DateTime.tryParse(createdAt) : null);
  return d == null ? 'Unknown' : '${d.day}/${d.month}/${d.year}';
}

String formatAmount(double v) => v.toStringAsFixed(2);

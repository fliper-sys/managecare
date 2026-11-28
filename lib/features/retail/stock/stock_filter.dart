/// Pure stock-list logic for the v2 Stock screen, kept free of providers so
/// it can be tested on its own.
library;

/// A product reduced to what the list needs.
class StockEntry {
  const StockEntry({
    required this.id,
    required this.name,
    required this.category,
    required this.stock,
    required this.price,
    this.barcode,
    this.emoji = '📦',
    this.unit = 'pc',
  });

  final String id;
  final String name;
  final String category;
  final double stock;
  final double price;
  final String? barcode;
  final String emoji;
  final String unit;
}

enum StockStatus { inStock, low, out }

/// Below this many units an item counts as low, the same line the old screen
/// and the Retail home use.
const double lowStockBelow = 10;

/// Out is checked first. (The old screen tested "below 10" first, so an item
/// at zero showed "Low Stock" and never "Out of Stock".)
StockStatus statusOf(double stock) {
  if (stock <= 0) return StockStatus.out;
  if (stock < lowStockBelow) return StockStatus.low;
  return StockStatus.inStock;
}

/// 12 -> "12", 2.5 -> "2.5", 0.25 -> "0.25".
String qtyLabel(double q) {
  if (q == q.roundToDouble()) return q.toStringAsFixed(0);
  final s = q.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

class StockCounts {
  const StockCounts({required this.all, required this.low, required this.out});
  final int all, low, out;
}

StockCounts countStock(Iterable<StockEntry> items) {
  var low = 0, out = 0, all = 0;
  for (final e in items) {
    all++;
    switch (statusOf(e.stock)) {
      case StockStatus.low:
        low++;
      case StockStatus.out:
        out++;
      case StockStatus.inStock:
        break;
    }
  }
  return StockCounts(all: all, low: low, out: out);
}

/// Distinct categories, sorted, with 'All' first. Empty categories are
/// shown as 'Uncategorised' rather than dropped.
List<String> categoriesOf(Iterable<StockEntry> items) {
  final set = <String>{for (final e in items) e.category.trim().isEmpty ? 'Uncategorised' : e.category.trim()};
  final list = set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return ['All', ...list];
}

/// Filters by category, status (null = any) and a search over name, barcode
/// and category. Sorted by name so the list is predictable; the status chips
/// are how you focus on low or out items.
List<StockEntry> filterStock(
  Iterable<StockEntry> items, {
  String query = '',
  String category = 'All',
  StockStatus? status,
}) {
  final q = query.trim().toLowerCase();
  final out = <StockEntry>[];
  for (final e in items) {
    final cat = e.category.trim().isEmpty ? 'Uncategorised' : e.category.trim();
    if (category != 'All' && cat != category) continue;
    if (status != null && statusOf(e.stock) != status) continue;
    if (q.isNotEmpty) {
      final hit = e.name.toLowerCase().contains(q) ||
          (e.barcode ?? '').toLowerCase().contains(q) ||
          cat.toLowerCase().contains(q);
      if (!hit) continue;
    }
    out.add(e);
  }
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

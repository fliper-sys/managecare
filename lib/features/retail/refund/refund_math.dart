/// Return and refund maths for the Retail refund screen. Pure Dart.
///
/// What the server does (routes/returns.js): it records the return, adds the
/// refund to the sale's `return_amount`, adds each returned quantity to
/// `returned_quantities[productId]`, and sets the status to refunded once the
/// total returned covers the sale. It does not check quantities or amounts and
/// it does not restore stock; the app does both, so the checks live here.
library;

double _n(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '')) ?? 0;
  return 0;
}

Map<String, dynamic>? _item(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return null;
}

/// What the customer paid for the sale. `final_amount` is what the server
/// compares the refunds against, so it is read first.
double paidAmount(Map<String, dynamic> sale) {
  for (final k in const ['finalAmount', 'final_amount', 'totalAmount', 'total_amount', 'total']) {
    final v = _n(sale[k]);
    if (v > 0) return v;
  }
  return 0;
}

double alreadyRefunded(Map<String, dynamic> sale) => _n(sale['returnAmount'] ?? sale['return_amount']);

/// What can still be refunded on this sale.
double refundableLeft(Map<String, dynamic> sale) {
  final left = paidAmount(sale) - alreadyRefunded(sale);
  return left < 0 ? 0 : _round2(left);
}

double _round2(double v) => (v * 100).round() / 100;

class RefundLine {
  RefundLine({
    required this.productId,
    required this.name,
    required this.remaining,
    required this.unitPrice,
    required this.unitLabel,
    this.stockPerUnit = 1,
    this.selected = 0,
  });

  final String productId;
  final String name;

  /// Units that can still come back (sold minus already returned).
  final int remaining;

  /// Price per sale unit as it was sold, before any sale-level discount or tax.
  final double unitPrice;
  final String unitLabel;

  /// Base units of stock in one sale unit (12 for a carton of 12).
  final double stockPerUnit;
  int selected;

  /// Base units to put back into stock for what is selected.
  double get stockToRestore => selected * stockPerUnit;
}

/// The lines of [sale] that still have something to return. Lines fully
/// returned already are left out.
List<RefundLine> refundLines(Map<String, dynamic> sale) {
  final items = sale['items'];
  if (items is! List) return [];
  final rq = sale['returnedQuantities'] ?? sale['returned_quantities'];
  final returned = <String, double>{};
  if (rq is Map) {
    rq.forEach((k, v) => returned[k.toString()] = _n(v));
  }
  final lines = <RefundLine>[];
  for (final raw in items) {
    final it = _item(raw);
    if (it == null) continue;
    final id = (it['productId'] ?? it['product_id'] ?? '').toString();
    final sold = _n(it['quantity'] ?? it['qty']).toInt();
    final back = (returned[id] ?? 0).toInt();
    final remaining = (sold - back).clamp(0, sold);
    if (remaining <= 0) continue;
    final mult = _n(it['saleUnitMultiplier'] ?? it['sale_unit_multiplier']);
    lines.add(RefundLine(
      productId: id,
      name: (it['productName'] ?? it['product_name'] ?? it['name'] ?? 'Unknown').toString(),
      remaining: remaining,
      unitPrice: _n(it['price'] ?? it['unitPrice'] ?? it['unit_price']),
      unitLabel: (it['saleUnit'] ?? it['sale_unit'] ?? it['unit'] ?? '').toString(),
      stockPerUnit: mult > 0 ? mult : 1,
    ));
  }
  return lines;
}

/// Paid amount divided by the sum of the lines as sold. 1 when there was no
/// discount or tax; below 1 after a discount; above 1 when tax was added. A
/// refund is scaled by it so a full return gives back what was paid and no
/// more. (The old screen refunded the line price, ignoring both.)
double paidRatio(Map<String, dynamic> sale) {
  final items = sale['items'];
  if (items is! List) return 1;
  var sum = 0.0;
  for (final raw in items) {
    final it = _item(raw);
    if (it == null) continue;
    sum += _n(it['price'] ?? it['unitPrice'] ?? it['unit_price']) * _n(it['quantity'] ?? it['qty']);
  }
  final paid = paidAmount(sale);
  if (sum <= 0 || paid <= 0) return 1;
  return paid / sum;
}

/// The amount to refund for the selected quantities, to the kobo.
/// Never more than [refundableLeft]; if every remaining unit of every line is
/// selected, exactly what is left, so rounding cannot strand a kobo.
double refundAmount(Map<String, dynamic> sale, List<RefundLine> lines) {
  final left = refundableLeft(sale);
  final picked = lines.where((l) => l.selected > 0).toList();
  if (picked.isEmpty) return 0;
  final everything = lines.every((l) => l.selected == l.remaining);
  if (everything) return left;
  final ratio = paidRatio(sale);
  final raw = picked.fold<double>(0, (s, l) => s + l.unitPrice * l.selected) * ratio;
  final amount = _round2(raw);
  return amount > left ? left : amount;
}

/// Why the refund cannot go ahead, or null. Messages are for the cashier.
String? refundProblem(Map<String, dynamic> sale, List<RefundLine> lines, String reason) {
  if (lines.every((l) => l.selected == 0)) return 'Choose at least one item to return';
  if (reason.trim().isEmpty) return 'Choose a reason';
  if (refundAmount(sale, lines) <= 0) return 'Nothing left to refund on this sale';
  return null;
}

/// The reason text the server stores: the chosen reason, or "Other: details".
String reasonText(String chosen, String details) {
  if (chosen != 'Other') return chosen;
  final d = details.trim();
  return d.isEmpty ? 'Other' : 'Other: $d';
}

const refundReasons = ['Defective', 'Wrong item', 'Not as described', 'Changed mind', 'Damaged in transit', 'Other'];

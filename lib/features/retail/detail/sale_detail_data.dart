/// What the sale detail screen shows, read from the loose sale maps the
/// backend and the offline database return (snake_case and camelCase both).
library;

import '../refund/refund_math.dart' show alreadyRefunded, paidAmount;

double _n(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '')) ?? 0;
  return 0;
}

String? _s(Map<String, dynamic> m, List<String> keys) {
  for (final k in keys) {
    final v = m[k];
    if (v != null && v.toString().trim().isNotEmpty) return v.toString().trim();
  }
  return null;
}

class DetailLine {
  const DetailLine({required this.name, required this.quantity, required this.unitPrice, required this.total, required this.returned, this.unit = ''});
  final String name;
  final double quantity;
  final double unitPrice;
  final double total;

  /// Units already returned on refunds.
  final double returned;
  final String unit;
}

class PaymentPart {
  const PaymentPart(this.method, this.amount);
  final String method;
  final double amount;
}

class SaleDetail {
  const SaleDetail({
    required this.lines,
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.paid,
    required this.refunded,
    required this.status,
    required this.paymentMethod,
    required this.payments,
    required this.customer,
    required this.soldBy,
    required this.storeId,
    required this.reference,
  });

  final List<DetailLine> lines;
  final double subtotal;
  final double discount;
  final double tax;
  final double paid;
  final double refunded;
  final String status;
  final String paymentMethod;

  /// Non-empty for a split payment.
  final List<PaymentPart> payments;
  final String customer;
  final String? soldBy;
  final String? storeId;
  final String reference;

  double get net => (paid - refunded) < 0 ? 0 : paid - refunded;
  bool get hasRefund => refunded > 0;
  bool get isFullyRefunded => status.toLowerCase() == 'refunded';

  factory SaleDetail.fromMap(Map<String, dynamic> sale) {
    final rq = sale['returnedQuantities'] ?? sale['returned_quantities'];
    final returned = <String, double>{};
    if (rq is Map) rq.forEach((k, v) => returned[k.toString()] = _n(v));

    final lines = <DetailLine>[];
    var subtotal = 0.0;
    final items = sale['items'];
    if (items is List) {
      for (final raw in items) {
        if (raw is! Map) continue;
        final it = Map<String, dynamic>.from(raw);
        final qty = _n(it['quantity'] ?? it['qty']);
        final unit = _n(it['price'] ?? it['unitPrice'] ?? it['unit_price']);
        var total = _n(it['total'] ?? it['subtotal']);
        if (total <= 0) total = unit * qty;
        subtotal += total;
        final id = (it['productId'] ?? it['product_id'] ?? '').toString();
        lines.add(DetailLine(
          name: _s(it, ['productName', 'product_name', 'name']) ?? 'Item',
          quantity: qty,
          unitPrice: unit,
          total: total,
          returned: returned[id] ?? 0,
          unit: _s(it, ['saleUnit', 'sale_unit', 'unit']) ?? '',
        ));
      }
    }

    final bd = sale['paymentBreakdown'] ?? sale['payment_breakdown'];
    final parts = <PaymentPart>[];
    if (bd is Map) {
      bd.forEach((k, v) {
        final amount = _n(v);
        if (amount > 0) parts.add(PaymentPart(_title(k.toString()), amount));
      });
    }

    final paid = paidAmount(sale);
    return SaleDetail(
      lines: lines,
      subtotal: subtotal > 0 ? subtotal : paid,
      discount: _n(sale['discountAmount'] ?? sale['discount_amount'] ?? sale['discount']),
      tax: _n(sale['taxAmount'] ?? sale['tax_amount'] ?? sale['tax']),
      paid: paid,
      refunded: alreadyRefunded(sale),
      status: (sale['status'] ?? 'completed').toString(),
      paymentMethod: _s(sale, ['paymentMethod', 'payment_method']) ?? 'Cash',
      payments: parts,
      customer: _s(sale, ['customerName', 'customer_name', 'customer', 'buyerName']) ?? 'Walk-in Customer',
      soldBy: _s(sale, ['workerName', 'worker_name', 'cashierName', 'createdByName', 'soldBy']),
      storeId: _s(sale, ['storeId', 'store_id']),
      reference: _s(sale, ['referenceId', 'receiptNumber']) ?? (sale['id'] ?? '').toString(),
    );
  }
}

String _title(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

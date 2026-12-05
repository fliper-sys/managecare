/// Pure parsing for the petroleum badge bar and accountability screen. The
/// backend has used several key spellings over time; each reader tries them
/// in the same order the old screens did.
library;

double badgeNumber(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString().replaceAll(',', '') ?? '') ?? 0;
}

List<Map<String, dynamic>> badgeRows(dynamic v) => v is List ? [for (final r in v.whereType<Map>()) Map<String, dynamic>.from(r)] : <Map<String, dynamic>>[];

dynamic _first(Map<String, dynamic> m, List<String> keys) {
  for (final k in keys) {
    final v = m[k];
    if (v != null) return v;
  }
  return null;
}

String _s(dynamic v, [String d = '']) => (v ?? d).toString();

String badgeId(Map<String, dynamic> b) => _s(_first(b, ['id', 'badge_id', 'badgeId']));

String badgeLabelNumber(Map<String, dynamic> b) => _s(_first(b, ['badge_number', 'badgeNumber', 'badge_code', 'badgeCode', 'number', 'name']) ?? badgeId(b));

class ReconRow {
  const ReconRow({required this.productId, required this.name, required this.expected, required this.actual, required this.variance, required this.actualRaw});
  final String productId, name;
  final double expected, actual, variance;
  final String actualRaw;
}

ReconRow reconRow(Map<String, dynamic> r) {
  final expected = badgeNumber(_first(r, ['expected_quantity', 'expectedQuantity', 'expected_balance', 'expectedBalance', 'expected']));
  final actual = badgeNumber(_first(r, ['actual_quantity', 'actualQuantity', 'actual']));
  final variance = badgeNumber(_first(r, ['variance', 'physical_variance', 'physicalVariance']) ?? (actual - expected));
  return ReconRow(
    productId: _s(_first(r, ['product_id', 'productId', 'id'])),
    name: _s(_first(r, ['product_name', 'productName', 'name']), 'Product'),
    expected: expected,
    actual: actual,
    variance: variance,
    actualRaw: _s(_first(r, ['actual_quantity', 'actualQuantity'])),
  );
}

({String method, double amount}) paymentRow(Map<String, dynamic> r) => (method: _s(_first(r, ['method', 'payment_method', 'paymentMethod', 'name']), 'Payment'), amount: badgeNumber(_first(r, ['amount', 'total', 'amount_total'])));

({String bank, String date, double amount}) depositRow(Map<String, dynamic> r) => (
      bank: _s(_first(r, ['bank_name', 'bankName', 'bank', 'reference']), 'Deposit'),
      date: _s(_first(r, ['deposit_date', 'depositDate', 'date'])),
      amount: badgeNumber(_first(r, ['allocated_amount', 'amount', 'total', 'deposit_amount'])),
    );

/// The sections of the accountability payload.
({List<Map<String, dynamic>> products, double expected, List<Map<String, dynamic>> payments, List<Map<String, dynamic>> deposits}) accountability(Map<String, dynamic> d) => (
      products: badgeRows(d['products'] ?? d['reconciliation'] ?? d['items']),
      expected: badgeNumber(_first(d, ['badge_expected_balance', 'badgeExpectedBalance', 'expected_balance', 'expectedBalance'])),
      payments: badgeRows(d['payment_methods'] ?? d['paymentMethods'] ?? d['payments']),
      deposits: badgeRows(d['bank_deposits'] ?? d['bankDeposits'] ?? d['deposits']),
    );

/// A tank dip must be zero or more.
bool validDip(double? q) => q != null && q >= 0;
bool validAllocation(double? a) => a != null && a > 0;

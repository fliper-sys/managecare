/// Pure rules for the v2 customer details screen. Same fields and fallbacks
/// as the old screen.
library;

String detailName(Map<String, dynamic> c) => (c['fullName'] ?? c['name'] ?? 'Unknown').toString();

/// Up to two initials, or 'C' when there is no name.
String initialsOf(String name) {
  final s = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).take(2).map((p) => p[0].toUpperCase()).join();
  return s.isEmpty ? 'C' : s;
}

String detailValue(Object? v) {
  final s = (v ?? '').toString().trim();
  return s.isEmpty ? 'N/A' : s;
}

bool isActiveCustomer(Map<String, dynamic> c) => c['isActive'] != false && c['isActive'] != 0;

double readAmount(Object? v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0.0;

int readCount(Object? v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0;

/// Orders count: the old screen preferred totalOrders, then totalTransactions.
int orderCount(Map<String, dynamic> c) => readCount(c['totalOrders'] ?? c['totalTransactions']);

double totalSpent(Map<String, dynamic> c) => readAmount(c['totalPurchases'] ?? c['totalSpent']);

int loyaltyPoints(Map<String, dynamic> c) => readCount(c['loyaltyPoints']);

/// Accepts a DateTime, an ISO string, or anything with toDate() (a Firestore
/// Timestamp) so this file needs no Firebase import.
DateTime? toDate(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v);
  try {
    final d = (v as dynamic).toDate();
    if (d is DateTime) return d;
  } catch (_) {}
  return null;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String dayLabel(DateTime? d) => d == null ? 'Unknown' : '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';

String timeLabel(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${h.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// One purchase row, ready to draw.
class PurchaseLine {
  const PurchaseLine({required this.id, required this.total, required this.itemCount, required this.method, required this.when});
  final String id;
  final double total;
  final int itemCount;
  final String method;
  final DateTime? when;
}

PurchaseLine purchaseLine(Map<String, dynamic> p) => PurchaseLine(
      id: (p['saleId'] ?? p['orderId'] ?? 'N/A').toString(),
      total: readAmount(p['totalAmount'] ?? p['total']),
      itemCount: (p['items'] as List?)?.length ?? 0,
      method: (p['paymentMethod'] ?? 'Unknown').toString().toUpperCase(),
      when: toDate(p['createdAt']),
    );

/// Newest first; rows without a date go last.
List<PurchaseLine> sortedPurchases(List<Map<String, dynamic>> raw) {
  final lines = raw.map(purchaseLine).toList();
  lines.sort((a, b) {
    if (a.when == null && b.when == null) return 0;
    if (a.when == null) return 1;
    if (b.when == null) return -1;
    return b.when!.compareTo(a.when!);
  });
  return lines;
}

/// Average sale across the loaded history, 0 when there is none.
double averageSale(List<PurchaseLine> lines) => lines.isEmpty ? 0 : lines.fold<double>(0, (s, l) => s + l.total) / lines.length;

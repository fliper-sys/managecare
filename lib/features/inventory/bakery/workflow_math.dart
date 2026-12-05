/// Pure rules for the bakery requests screen.
library;

const spoilageReasons = ['Damaged', 'Spoiled', 'Expired', 'Contaminated', 'Other'];

/// Who may approve or reject: owners and these roles.
bool canApproveRole(String role, {bool isOwner = false}) => isOwner || const {'owner', 'admin', 'sub_admin', 'manager'}.contains(role.toLowerCase().trim());

/// Decided records only (anything not pending), in the order given.
List<Map<String, dynamic>> resolved(List<Map<String, dynamic>> records) => [for (final r in records) if (r['status'] != 'pending') r];

/// A positive number from text, or null.
double? positiveQuantity(String text) {
  final v = double.tryParse(text.trim());
  return v == null || v <= 0 ? null : v;
}

String requestDate(Object? value) {
  final d = DateTime.tryParse(value?.toString() ?? '');
  if (d == null) return 'Date unavailable';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.day}/${d.month}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

enum RecordState { pending, approved, rejected, other }

RecordState stateOf(Map<String, dynamic> r) => switch ((r['status'] ?? 'approved').toString().toLowerCase()) {
      'pending' => RecordState.pending,
      'approved' => RecordState.approved,
      'rejected' => RecordState.rejected,
      _ => RecordState.other,
    };

/// Lines shown under the title of a record.
List<String> recordLines(Map<String, dynamic> r, {required bool spoilage}) {
  final qty = ((r['quantity'] as num?) ?? 0).toDouble();
  String s(Object? v) => (v ?? '').toString();
  return [
    'Quantity: ${qty.toStringAsFixed(2)} ${s(r['unit'])}'.trim(),
    if (spoilage) 'Reason: ${s(r['reason'])}',
    if (!spoilage && s(r['bakerName']).isNotEmpty) 'Assigned to: ${s(r['bakerName'])}',
    if (s(r['notes']).isNotEmpty) 'Notes: ${s(r['notes'])}',
    'Submitted: ${requestDate(r['createdAt'])}',
  ];
}

/// Items matching a search over name and SKU, for the item picker.
List<Map<String, dynamic>> pickable(List<Map<String, dynamic>> items, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return items;
  return [for (final i in items) if ((i['name'] ?? '').toString().toLowerCase().contains(q) || (i['sku'] ?? '').toString().toLowerCase().contains(q)) i];
}

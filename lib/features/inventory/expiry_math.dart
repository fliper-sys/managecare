/// Pure rules for the expiry tracker.
library;

import '../../services/inventory_expiry_service.dart';

enum ExpiryFilter { all, expired, today, week, month }

enum ExpirySeverity { expired, today, soon, ok }

ExpirySeverity severityOf(InventoryExpiryAlert a) {
  if (a.isExpired) return ExpirySeverity.expired;
  if (a.expiresToday) return ExpirySeverity.today;
  if (a.expiresWithin7Days) return ExpirySeverity.soon;
  return ExpirySeverity.ok;
}

bool matchesFilter(InventoryExpiryAlert a, ExpiryFilter f) => switch (f) {
      ExpiryFilter.all => true,
      ExpiryFilter.expired => a.isExpired,
      ExpiryFilter.today => a.expiresToday,
      ExpiryFilter.week => a.expiresWithin7Days,
      ExpiryFilter.month => a.expiresWithin30Days,
    };

/// Search over product, category, unit, batch label and source.
bool matchesQuery(InventoryExpiryAlert a, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return [a.productName, a.category, a.unit, a.batchLabel ?? '', a.source].join(' ').toLowerCase().contains(q);
}

List<InventoryExpiryAlert> filterExpiry(List<InventoryExpiryAlert> all, {ExpiryFilter filter = ExpiryFilter.all, String query = ''}) => [for (final a in all) if (matchesFilter(a, filter) && matchesQuery(a, query)) a];

String statusText(InventoryExpiryAlert a) {
  if (a.isExpired) return 'This stock has expired and should be reviewed immediately.';
  if (a.expiresToday) return 'This stock reaches its expiry date today.';
  final d = a.daysUntilExpiry;
  return 'This stock expires in $d day${d == 1 ? '' : 's'}.';
}

String badgeText(InventoryExpiryAlert a) {
  if (a.isExpired) return 'Expired';
  if (a.expiresToday) return 'Today';
  return '${a.daysUntilExpiry}d';
}

String quantityText(InventoryExpiryAlert a) => '${a.quantity.toStringAsFixed(a.quantity % 1 == 0 ? 0 : 2)} ${a.unit}';

String sourceText(InventoryExpiryAlert a) => a.isBatchTracked ? 'Batch ${(a.batchLabel ?? '').isNotEmpty ? a.batchLabel : a.batchId}' : 'Inventory item';

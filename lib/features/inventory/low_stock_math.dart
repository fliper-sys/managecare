/// Pure rules for the low-stock screen.
library;

enum HealthLevel { healthy, caution, warning, critical }

/// Same bands as `LowStockSummary.healthStatus`.
HealthLevel healthLevel(double percentageLow) {
  if (percentageLow > 50) return HealthLevel.critical;
  if (percentageLow > 20) return HealthLevel.warning;
  if (percentageLow > 0) return HealthLevel.caution;
  return HealthLevel.healthy;
}

/// A starting quantity for a reorder: enough to reach the threshold, at least 1.
int suggestedReorder({required int quantity, required int threshold}) {
  final gap = threshold - quantity;
  return gap < 1 ? 1 : gap;
}

/// The slider keeps whole units between 1 and 100.
int clampThreshold(num v) => v.round().clamp(1, 100);

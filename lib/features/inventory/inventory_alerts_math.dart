/// Pure rules for the inventory alerts screen.
library;

enum AlertTab { all, critical, warning }

/// Stock as a share of the minimum, in percent. A minimum of zero (not set)
/// reads as healthy instead of dividing by zero.
double stockPercent(num current, num minimum) => minimum <= 0 ? 100 : current / minimum * 100;

/// Bar fill, 0..1.
double stockFill(num current, num minimum) => (stockPercent(current, minimum) / 100).clamp(0.0, 1.0);

bool matchesTab(String severity, AlertTab tab) => switch (tab) {
      AlertTab.all => true,
      AlertTab.critical => severity == 'critical',
      AlertTab.warning => severity == 'warning',
    };

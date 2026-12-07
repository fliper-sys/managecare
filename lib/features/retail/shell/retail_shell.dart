import 'package:flutter/material.dart';
import '../../../shared_features/active_profile.dart';
import 'package:provider/provider.dart';

import '../../../business_profiles/business_profiles.dart';
import '../../../core/constants/routes.dart' show Routes;
import '../../../design/components/components.dart';
import '../../../providers/business_provider.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/retail_history_screen.dart';
import '../home/retail_access_scope.dart';
import '../home/retail_home_screen.dart';
import '../reports/retail_reports_screen.dart';
import '../stock/retail_stock_screen.dart';

/// Retail on v2: the demo's floating tab bar over the retail screens.
///
///   Home · Sales  [ + New sale ]  Stock · Reports
///
/// Home, Sales, Stock and Reports live inside the shell and keep their state
/// while you move between them (each is built the first time it is opened).
/// New sale opens the POS full screen, so it does not change the selected tab.
///
/// Reached only through `UiV2Switch` on the retail dashboard route, so other
/// business types never see it.
class RetailShell extends StatelessWidget {
  const RetailShell({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const SizedBox.shrink();
    // The scope also resets the selected tab when the business changes.
    return TenantScope(tenantId: id, child: const _ShellBody());
  }
}

class _ShellBody extends StatefulWidget {
  const _ShellBody();
  @override
  State<_ShellBody> createState() => _ShellBodyState();
}

class _ShellBodyState extends State<_ShellBody> {
  /// The centre button rises this far above the bar. Scaffold already adds the
  /// bar's own height to the body's bottom inset (extendBody), so screens
  /// inside only need this extra.
  static const double centerRise = 28;

  static const _tabs = [
    PillTabItem(label: 'Home', icon: Icons.home_rounded),
    PillTabItem(label: 'Sales', icon: Icons.receipt_long_rounded),
    PillTabItem(label: 'Stock', icon: Icons.inventory_2_rounded),
    PillTabItem(label: 'Reports', icon: Icons.insights_rounded),
  ];

  int _index = 0;
  final Set<int> _visited = {0};

  static const _tabNeeds = ['', 'sales_history', 'low_stock', 'reports'];

  void _select(int i) {
    final need = _tabNeeds[i];
    if (need.isNotEmpty && !retailAccessOf(context, listen: false).allows(need)) {
      explainLocked(context, _tabs[i].label);
      return;
    }
    if (i == _index) return;
    setState(() {
      _index = i;
      _visited.add(i);
    });
  }

  Widget _tab(int i, Widget screen) {
    if (!_visited.contains(i)) return const SizedBox.shrink();
    return Builder(builder: (context) {
      final mq = MediaQuery.of(context); // already includes the bar's height
      return MediaQuery(
        data: mq.copyWith(padding: mq.padding.copyWith(bottom: mq.padding.bottom + centerRise)),
        child: screen,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final profile = activeProfile(context);
    final bottom = MediaQuery.of(context).padding.bottom;
    return PopScope(
      // Back from any other tab goes to Home before leaving the app area.
      canPop: _index == 0,
      onPopInvoked: (didPop) {
        if (!didPop) setState(() => _index = 0);
      },
      child: Scaffold(
        extendBody: true,
        body: IndexedStack(
          index: _index,
          children: [
            _tab(0, const RetailHomeScreen()),
            _tab(1, const RetailHistoryScreen(embedded: true)),
            _tab(2, const RetailStockScreen(embedded: true)),
            _tab(3, const RetailReportsScreen(embedded: true)),
          ],
        ),
        bottomNavigationBar: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + bottom),
          child: PillTabBar(
            items: _tabs,
            selectedIndex: _index,
            onSelected: _select,
            accent: profile.accent,
            centerLabel: profile.terms.newSale,
            centerIcon: Icons.add_rounded,
            onCenterTap: () {
              if (!retailAccessOf(context, listen: false).allows('pos')) {
                explainLocked(context, 'New sale');
                return;
              }
              Navigator.of(context).pushNamed(Routes.retailPos);
            },
          ),
        ),
      ),
    );
  }
}

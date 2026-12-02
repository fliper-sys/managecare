import 'package:flutter/material.dart';
import '../../../shared_features/active_profile.dart';
import 'package:provider/provider.dart';

import '../../../business_profiles/business_profiles.dart';
import '../../../core/constants/routes.dart' show Routes;
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/v2_route.dart';
import '../../../presentation/industry_specific/retail/screens/add_product_screen.dart';
import '../../../presentation/sales/screens/customer_tracking_screen.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/customer_provider.dart';
import '../../../providers/retail_provider.dart';
import '../credit/credit_repository.dart';
import '../credit/customer_ledger_screen.dart';
import '../credit/retail_credit_screen.dart';
import '../history/sale_permissions.dart';
import 'spotlight_data.dart';

/// One search for the whole store: quick actions, products and customers.
Future<void> showSpotlight(BuildContext context) {
  final nav = Navigator.of(context);
  final retail = context.read<RetailProvider>();
  final customers = context.read<CustomerProvider>();
  final auth = context.read<AuthProvider>();
  final businessId = context.read<BusinessProvider>().currentBusiness?.id;
  final manager = canManageCredit(auth);

  final items = <SpotlightItem>[
    const SpotlightItem(kind: SpotlightKind.action, id: 'sale', title: 'New sale', subtitle: 'Open the till', keywords: ['pos', 'sell', 'checkout']),
    const SpotlightItem(kind: SpotlightKind.action, id: 'add', title: 'Add item', subtitle: 'New product', keywords: ['product', 'create']),
    const SpotlightItem(kind: SpotlightKind.action, id: 'history', title: 'Sales history', subtitle: 'Past sales and receipts', keywords: ['receipts', 'refund', 'orders']),
    const SpotlightItem(kind: SpotlightKind.action, id: 'stock', title: 'Stock', subtitle: 'Products and levels', keywords: ['inventory', 'products', 'low']),
    const SpotlightItem(kind: SpotlightKind.action, id: 'reports', title: 'Reports', subtitle: 'Sales and top products', keywords: ['analytics', 'totals']),
    if (manager) const SpotlightItem(kind: SpotlightKind.action, id: 'credit', title: 'Credit', subtitle: 'Who owes you', keywords: ['debt', 'owe', 'debtors']),
    for (final p in retail.products)
      SpotlightItem(
        kind: SpotlightKind.product,
        id: p.id,
        title: p.name,
        subtitle: '${formatNaira(p.price)} · ${p.stock % 1 == 0 ? p.stock.toInt() : p.stock} in stock',
        keywords: [if (p.barcode != null) p.barcode!, p.category],
      ),
    for (final c in customers.customers)
      SpotlightItem(kind: SpotlightKind.customer, id: c.id, title: c.name, subtitle: c.phone ?? c.email ?? '', keywords: [if (c.phone != null) c.phone!, if (c.email != null) c.email!]),
  ];

  void open(SpotlightItem item) {
    switch (item.kind) {
      case SpotlightKind.action:
        switch (item.id) {
          case 'sale':
            nav.pushNamed(Routes.retailPos);
          case 'add':
            nav.pushNamed(Routes.retailAddProduct);
          case 'history':
            nav.pushNamed(Routes.salesHistory);
          case 'stock':
            nav.pushNamed(Routes.retailProducts);
          case 'reports':
            nav.pushNamed(Routes.retailStoreReports);
          case 'credit':
            nav.push(v2Route<void>((_) => const RetailCreditScreen()));
        }
      case SpotlightKind.product:
        final p = retail.products.where((x) => x.id == item.id).firstOrNull;
        if (p != null) nav.push(v2Route<void>((_) => AddProductScreen(product: p)));
      case SpotlightKind.customer:
        if (manager && businessId != null) {
          nav.push(v2Route<void>((_) => CustomerLedgerScreen(repo: CreditRepository(businessId), customerId: item.id, name: item.title)));
        } else {
          nav.push(v2Route<void>((_) => const CustomerTrackingScreen()));
        }
    }
  }

  return showManageSheet<void>(
    context,
    title: 'Search',
    builder: (ctx) => _SpotlightBody(
      items: items,
      onPick: (item) {
        Navigator.of(ctx).pop();
        open(item);
      },
    ),
  );
}

class _SpotlightBody extends StatefulWidget {
  const _SpotlightBody({required this.items, required this.onPick});
  final List<SpotlightItem> items;
  final ValueChanged<SpotlightItem> onPick;
  @override
  State<_SpotlightBody> createState() => _SpotlightBodyState();
}

class _SpotlightBodyState extends State<_SpotlightBody> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final results = spotlightSearch(_q, widget.items);
    final height = MediaQuery.of(context).size.height * 0.6;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: height,
        child: Column(children: [
          ManageField(
            accent: accent,
            autofocus: true,
            hint: 'Search items, customers or actions',
            prefixIcon: Icons.search_rounded,
            onChanged: (v) => setState(() => _q = v),
            onSubmitted: (_) {
              if (results.isNotEmpty) widget.onPick(results.first);
            },
          ),
          const SizedBox(height: AppTokens.s8),
          Expanded(
            child: results.isEmpty
                ? Center(child: Text('Nothing found for "${_q.trim()}"', style: AppType.sans(size: 14, color: t.inkMuted)))
                : ListView.builder(
                    itemCount: results.length,
                    itemBuilder: (_, i) {
                      final r = results[i];
                      final first = i == 0 || results[i - 1].kind != r.kind;
                      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (first)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s12, 0, AppTokens.s4),
                            child: Semantics(
                              header: true,
                              child: Text(
                                switch (r.kind) { SpotlightKind.action => 'ACTIONS', SpotlightKind.product => 'ITEMS', SpotlightKind.customer => 'CUSTOMERS' },
                                style: AppType.sans(size: 11, weight: FontWeight.w800, color: t.inkMuted),
                              ),
                            ),
                          ),
                        TactilePressable(
                          onTap: () => widget.onPick(r),
                          semanticLabel: '${r.title}, ${r.subtitle}',
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 52),
                            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4, vertical: AppTokens.s8),
                            child: Row(children: [
                              Icon(
                                switch (r.kind) { SpotlightKind.action => Icons.bolt_rounded, SpotlightKind.product => Icons.inventory_2_rounded, SpotlightKind.customer => Icons.person_rounded },
                                color: accent,
                              ),
                              const SizedBox(width: AppTokens.s12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                                  if (r.subtitle.isNotEmpty) Text(r.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
                                ]),
                              ),
                            ]),
                          ),
                        ),
                      ]);
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

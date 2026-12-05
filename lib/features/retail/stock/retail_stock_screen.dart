import 'package:flutter/material.dart';
import '../../../shared_features/active_profile.dart';
import 'package:provider/provider.dart';

import '../../../business_profiles/business_profiles.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../design/v2_route.dart';
import 'product_form_screen.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../shared_features/session/tenant_scope.dart';
import 'stock_filter.dart';

/// Retail stock list on v2. Reached only through `UiV2Switch` (the products
/// route) or as the Stock tab of the retail shell.
///
/// Same data and actions as the old `ProductManagementScreen`: list, search,
/// category filter, add, edit (existing form), delete. New: low and out
/// filters with counts, pull to refresh, and a correct Out of stock status.
class RetailStockScreen extends StatelessWidget {
  const RetailStockScreen({super.key, this.embedded = false});

  /// True when shown as a tab: no back button.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final id =
        context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const SizedBox.shrink();
    return TenantScope(tenantId: id, child: _StockBody(embedded: embedded));
  }
}

class _StockBody extends StatefulWidget {
  const _StockBody({required this.embedded});
  final bool embedded;
  @override
  State<_StockBody> createState() => _StockBodyState();
}

class _StockBodyState extends State<_StockBody> {
  String _query = '';
  String _category = 'All';
  StockStatus? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final retail = context.read<RetailProvider>();
      final id = context.read<BusinessProvider>().currentBusiness?.id;
      if (id != null && retail.products.isEmpty && !retail.isLoading)
        retail.initialize(id);
    });
  }

  List<StockEntry> _entries(RetailProvider r) => [
        for (final p in r.products)
          StockEntry(
            id: p.id,
            name: p.name,
            category: p.category,
            stock: p.stock,
            price: p.price,
            barcode: p.barcode,
            emoji: p.emoji,
            unit: p.unit,
          ),
      ];

  Future<void> _refresh() =>
      context.read<RetailProvider>().loadProducts(forceRefresh: true);

  void _add() => Navigator.of(context)
      .push(v2Route<void>((_) => const RetailProductFormScreen()));

  void _edit(String id) {
    final p = context
        .read<RetailProvider>()
        .products
        .where((e) => e.id == id)
        .firstOrNull;
    if (p == null) return;
    Navigator.of(context)
        .push(v2Route<void>((_) => RetailProductFormScreen(product: p)));
  }

  Future<void> _delete(StockEntry e) async {
    final retail = context.read<RetailProvider>();
    final ok = await showManageDialog<bool>(
      context,
      title: 'Delete product?',
      message: '"${e.name}" will be removed from your stock list.',
      actions: const [
        DialogAction('Delete', true, destructive: true),
        DialogAction('Cancel', false),
      ],
    );
    if (ok != true) return;
    try {
      await retail.deleteProduct(e.id);
      if (mounted)
        notify(context, 'Product deleted', subtitle: e.name, badge: 'DONE');
    } catch (err) {
      if (mounted)
        notify(context, 'Could not delete',
            subtitle: '$err', badge: 'FAILED', tone: IslandTone.warn);
    }
  }

  void _more(StockEntry e) {
    showActionSheet(context, title: e.name, items: [
      ActionSheetItem(
          icon: Icons.edit_rounded,
          label: 'Edit product',
          onTap: () => _edit(e.id)),
      ActionSheetItem(
          icon: Icons.delete_outline_rounded,
          label: 'Delete product',
          onTap: () => _delete(e)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final retail = context.watch<RetailProvider>();
    final all = _entries(retail);
    final counts = countStock(all);
    final categories = categoriesOf(all);
    if (!categories.contains(_category)) _category = 'All';
    final shown =
        filterStock(all, query: _query, category: _category, status: _status);
    final loading = retail.isLoading && all.isEmpty;

    return Scaffold(
      body: AmbientBackground(
        maxContentWidth: 720,
        accent: profile.accent,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                if (widget.embedded)
                  const SizedBox(width: AppTokens.s12)
                else
                  ManageIconButton(
                      tooltip: 'Back',
                      icon: Icon(Icons.arrow_back_rounded, color: t.ink),
                      onPressed: () => Navigator.of(context).maybePop()),
                Expanded(
                    child: Text('Stock',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.sans(
                            size: 20, weight: FontWeight.w800, color: t.ink))),
                ManageIconButton(
                    tooltip: 'Add product',
                    icon: Icon(Icons.add_rounded, color: t.ink),
                    onPressed: _add),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
              child: ManageField(
                accent: profile.accent,
                hint: 'Search name, barcode or category',
                prefixIcon: Icons.search_rounded,
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                children: [
                  ManageChip(
                      label: 'All',
                      count: counts.all,
                      on: _status == null,
                      accent: profile.accent,
                      onTap: () => setState(() => _status = null)),
                  ManageChip(
                      label: 'Low',
                      count: counts.low,
                      on: _status == StockStatus.low,
                      accent: profile.accent,
                      onTap: () => setState(() => _status =
                          _status == StockStatus.low ? null : StockStatus.low)),
                  ManageChip(
                      label: 'Out',
                      count: counts.out,
                      on: _status == StockStatus.out,
                      accent: profile.accent,
                      onTap: () => setState(() => _status =
                          _status == StockStatus.out ? null : StockStatus.out)),
                ],
              ),
            ),
            if (categories.length > 2)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                  children: [
                    for (final c in categories)
                      ManageChip(
                          label: c,
                          on: c == _category,
                          accent: profile.accent,
                          onTap: () => setState(() => _category = c)),
                  ],
                ),
              ),
            Expanded(
              child: loading
                  ? const _SkeletonList()
                  : RefreshIndicator(
                      onRefresh: _refresh,
                      color: profile.accent,
                      child: shown.isEmpty
                          ? ListView(children: [
                              Padding(
                                padding: const EdgeInsets.all(AppTokens.s32),
                                child: Column(children: [
                                  Text(
                                      all.isEmpty
                                          ? 'No products yet'
                                          : 'Nothing matches',
                                      style: AppType.sans(
                                          size: 16,
                                          weight: FontWeight.w800,
                                          color: t.ink)),
                                  const SizedBox(height: AppTokens.s8),
                                  Text(
                                    all.isEmpty
                                        ? 'Add your first product to start selling.'
                                        : 'Try another search or clear the filters.',
                                    textAlign: TextAlign.center,
                                    style: AppType.sans(
                                        size: 14, color: t.inkMuted),
                                  ),
                                ]),
                              ),
                            ])
                          : ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(AppTokens.s16,
                                  AppTokens.s8, AppTokens.s16, AppTokens.s24),
                              itemCount: shown.length,
                              itemBuilder: (context, i) => Padding(
                                padding:
                                    const EdgeInsets.only(bottom: AppTokens.s8),
                                child: StaggerIn(
                                  index: i < 12 ? i : 0,
                                  child: _StockRow(
                                      entry: shown[i],
                                      onTap: () => _edit(shown[i].id),
                                      onMore: () => _more(shown[i])),
                                ),
                              ),
                            ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _StockRow extends StatelessWidget {
  const _StockRow(
      {required this.entry, required this.onTap, required this.onMore});
  final StockEntry entry;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final status = statusOf(entry.stock);
    final (label, tone) = switch (status) {
      StockStatus.out => ('Out of stock', StatusTone.danger),
      StockStatus.low => (
          '${qtyLabel(entry.stock)} ${entry.unit} left',
          StatusTone.warning
        ),
      StockStatus.inStock => (
          '${qtyLabel(entry.stock)} ${entry.unit}',
          StatusTone.success
        ),
    };
    return ManageCard(
      onTap: onTap,
      semanticLabel: 'Edit ${entry.name}',
      padding: const EdgeInsets.fromLTRB(
          AppTokens.s16, AppTokens.s12, AppTokens.s4, AppTokens.s12),
      child: Row(children: [
        Text(entry.emoji, style: const TextStyle(fontSize: 24)),
        const SizedBox(width: AppTokens.s12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.sans(
                    size: 15, weight: FontWeight.w700, color: t.ink)),
            const SizedBox(height: 2),
            Row(children: [
              Text(formatNairaPrecise(entry.price),
                  style: AppType.mono(size: 13, color: t.inkMuted)),
              const SizedBox(width: AppTokens.s8),
              Flexible(
                  child: Text(entry.category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.sans(size: 12, color: t.inkFaint))),
            ]),
          ]),
        ),
        const SizedBox(width: AppTokens.s8),
        StatusChip(label: label, tone: tone),
        ManageIconButton(
            tooltip: 'Actions for ${entry.name}',
            icon: Icon(Icons.more_vert_rounded, color: t.inkMuted),
            onPressed: onMore),
      ]),
    );
  }
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList();
  @override
  Widget build(BuildContext context) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppTokens.s16),
        children: [
          for (var i = 0; i < 7; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: AppTokens.s8),
              child: SkeletonBlock(height: 64, radius: AppTokens.rCard),
            ),
        ],
      );
}

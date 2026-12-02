import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart' show Routes;
import '../../../core/utils/worker_permissions.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../widgets/fuel_kit.dart';
import 'fuel_stock_history_screen.dart';
import 'fuel_stock_math.dart';
import 'fuel_stock_sheets.dart';

/// Fuel stock on v2: totals, search, one card per fuel product, add and
/// update sheets. Same provider and history calls as the old `GasStockScreen`.
class FuelStockScreen extends StatelessWidget {
  const FuelStockScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const Scaffold(body: FuelMessage(title: 'No business selected'));
    return TenantScope(tenantId: id, child: _Body(businessId: id));
  }
}

class _Body extends StatefulWidget {
  const _Body({required this.businessId});
  final String businessId;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<RetailProvider>().initialize(widget.businessId));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<bool> _history(Product p, {required double prevStock, required double nextStock, required double prevPrice, required double nextPrice, required double prevCost, required double nextCost, required String action, required double change}) async {
    if (p.id.isEmpty) return false;
    final user = context.read<AuthProvider>().currentUser;
    try {
      await ManagecareApiClient.instance.post('/api/inventory/${widget.businessId}/${p.id}/history', body: {
        'change_type': action,
        'quantity_change': change,
        'quantity_after': nextStock,
        'performed_by_id': user?.id,
        'performed_by_name': user?.fullName ?? user?.email,
        'source': 'fuel_stock',
        'action': action,
        'product_name': p.name,
        'category': p.category,
        'unit': p.unit,
        'previous_stock': prevStock,
        'next_stock': nextStock,
        'previous_price': prevPrice,
        'next_price': nextPrice,
        'previous_cost': prevCost,
        'next_cost': nextCost,
        'price_changed': (prevPrice - nextPrice).abs() > 0.0001,
        'stock_changed': (prevStock - nextStock).abs() > 0.0001,
      });
      return true;
    } catch (e) {
      debugPrint('[FuelStock] History write failed: $e');
      return false;
    }
  }

  Future<void> _add() async {
    final accent = activeProfile(context).accent;
    final input = await showNewFuelSheet(context, accent: accent);
    if (input == null || !mounted) return;
    String? id;
    try {
      id = await context.read<RetailProvider>().addProduct(Product(
            id: '',
            name: input.name,
            price: input.price,
            cost: input.cost,
            stock: input.stock,
            category: input.category,
            emoji: input.unit == 'cyl' ? '🛢' : '⛽',
            unit: input.unit,
          ));
    } catch (e) {
      if (mounted) notify(context, 'Could not add fuel product', subtitle: '$e', tone: IslandTone.warn);
      return;
    }
    final ok = await _history(
      Product(id: id ?? '', name: input.name, price: input.price, cost: input.cost, stock: input.stock, category: input.category, unit: input.unit),
      prevStock: 0,
      nextStock: input.stock,
      prevPrice: 0,
      nextPrice: input.price,
      prevCost: 0,
      nextCost: input.cost,
      action: 'add_product',
      change: input.stock,
    );
    if (!mounted) return;
    if (!ok) notify(context, 'Added, but history was not saved', tone: IslandTone.warn);
    notify(context, '${input.name} added', subtitle: 'Fuel stock', badge: 'ADDED');
  }

  Future<void> _update(Product p) async {
    final accent = activeProfile(context).accent;
    final input = await showStockUpdateSheet(context, accent: accent, name: p.name, stock: p.stock, unit: p.unit, price: p.price, cost: p.cost);
    if (input == null || !mounted) return;
    final next = nextFuelStock(current: p.stock, entered: input.quantity, add: input.add);
    final updated = Product(
      id: p.id,
      name: p.name,
      price: input.price,
      cost: input.cost,
      wholesalePrice: p.wholesalePrice,
      stock: next,
      category: p.category,
      imageUrl: p.imageUrl,
      barcode: p.barcode,
      emoji: p.emoji,
      unit: p.unit,
      saleUnit: p.resolvedSaleUnit,
      saleUnitMultiplier: p.resolvedSaleUnitMultiplier,
    );
    try {
      await context.read<RetailProvider>().updateProduct(p.id, updated);
    } catch (e) {
      if (mounted) notify(context, 'Could not update fuel stock', subtitle: '$e', tone: IslandTone.warn);
      return;
    }
    final ok = await _history(
      updated,
      prevStock: p.stock,
      nextStock: next,
      prevPrice: p.price,
      nextPrice: input.price,
      prevCost: p.cost,
      nextCost: input.cost,
      action: input.add ? 'add_stock' : 'set_stock',
      change: fuelStockDelta(current: p.stock, entered: input.quantity, add: input.add),
    );
    if (!mounted) return;
    if (!ok) notify(context, 'Updated, but history was not saved', tone: IslandTone.warn);
    notify(context, '${p.name} updated', subtitle: '${next.toStringAsFixed(2)} ${p.unit}', badge: 'SAVED');
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final user = context.select<AuthProvider, (String, List<String>)>((a) => (a.currentUser?.role ?? '', a.currentUser?.permissions ?? const []));
    final allowed = WorkerPermissions.canAccessFuelStockForUser(user.$1, user.$2);

    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: !allowed
                ? Column(children: [
                    const FuelHeader(title: 'Fuel stock'),
                    const Expanded(child: FuelMessage(title: 'Access denied', body: 'You do not have permission to view fuel stock.')),
                  ])
                : Consumer<RetailProvider>(builder: (context, retail, _) {
                    final all = [
                      for (final p in retail.products)
                        if (isFuelStockItem(category: p.category, name: p.name, unit: p.unit)) p
                    ]..sort((a, b) => a.name.compareTo(b.name));
                    final shown = _query.isEmpty ? all : all.where((p) => p.name.toLowerCase().contains(_query) || p.category.toLowerCase().contains(_query)).toList();
                    final totals = fuelStockTotals(shown.map((p) => (stock: p.stock, cost: p.cost)));
                    return Column(children: [
                      FuelHeader(
                        title: 'Fuel stock',
                        trailing: [
                          ManageIconButton(
                            tooltip: 'Stock history',
                            icon: Icon(Icons.history_rounded, color: t.ink),
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FuelStockHistoryScreen(businessId: widget.businessId))),
                          ),
                          ManageIconButton(
                            tooltip: 'Procurement',
                            icon: Icon(Icons.shopping_bag_outlined, color: t.ink),
                            onPressed: () => Navigator.of(context).pushNamed(Routes.procurement),
                          ),
                        ],
                      ),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: retail.loadProducts,
                          color: profile.accent,
                          child: ListView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                            itemCount: shown.length + 1,
                            itemBuilder: (context, i) {
                              if (i == 0) {
                                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                  Row(children: [
                                    Expanded(child: FuelStat(label: 'Products', value: '${totals.products}')),
                                    const SizedBox(width: AppTokens.s8),
                                    Expanded(child: FuelStat(label: 'In stock', value: totals.stock.toStringAsFixed(2))),
                                    const SizedBox(width: AppTokens.s8),
                                    Expanded(child: FuelStat(label: 'Value at cost', value: formatNaira(totals.costValue))),
                                  ]),
                                  const SizedBox(height: AppTokens.s12),
                                  ManageField(
                                    controller: _search,
                                    hint: 'Search fuel products',
                                    prefixIcon: Icons.search_rounded,
                                    accent: profile.accent,
                                    onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                                  ),
                                  const SizedBox(height: AppTokens.s12),
                                  _AddRow(accent: profile.accent, onTap: _add),
                                  const SizedBox(height: AppTokens.s12),
                                  if (shown.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: AppTokens.s24),
                                      child: FuelMessage(
                                        title: _query.isEmpty ? 'No fuel products yet' : 'No match for “$_query”',
                                        body: _query.isEmpty ? 'Add petrol, diesel, kerosene or gas stock to get started.' : null,
                                      ),
                                    ),
                                ]);
                              }
                              final p = shown[i - 1];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                child: StaggerIn(index: i < 8 ? i : 0, child: _ProductCard(product: p, accent: profile.accent, onUpdate: () => _update(p))),
                              );
                            },
                          ),
                        ),
                      ),
                    ]);
                  }),
          ),
        ),
      ),
    );
  }
}

class _AddRow extends StatelessWidget {
  const _AddRow({required this.accent, required this.onTap});
  final Color accent;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: 'Add fuel product',
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.add_rounded, color: t.onAccent),
          const SizedBox(width: AppTokens.s8),
          Text('Add fuel product', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
        ]),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.accent, required this.onUpdate});
  final Product product;
  final Color accent;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final p = product;
    return ManageCard(
      onTap: onUpdate,
      semanticLabel: '${p.name}, ${p.stock.toStringAsFixed(2)} ${p.unit} in stock. Tap to update.',
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppTokens.tint(accent), shape: BoxShape.circle),
            child: Text(p.emoji, style: const TextStyle(fontSize: 20)),
          ),
          const SizedBox(width: AppTokens.s12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
              Text(fuelCategoryLabel(p.category), style: AppType.sans(size: 12, color: t.inkMuted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(p.stock.toStringAsFixed(2), style: AppType.mono(size: 18, weight: FontWeight.w800, color: t.ink)),
            Text(p.unit, style: AppType.sans(size: 12, color: t.inkMuted)),
          ]),
        ]),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          Expanded(child: _Price(label: 'Sell', value: formatNairaPrecise(p.price))),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: _Price(label: 'Cost', value: formatNairaPrecise(p.cost))),
        ]),
      ]),
    );
  }
}

class _Price extends StatelessWidget {
  const _Price({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12, vertical: AppTokens.s8),
      decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rRow)),
      child: Row(children: [
        Text(label, style: AppType.sans(size: 12, color: t.inkMuted)),
        const Spacer(),
        Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: AppType.mono(size: 14, weight: FontWeight.w700, color: t.ink)))),
      ]),
    );
  }
}

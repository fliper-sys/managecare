import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/routes.dart';
import '../../design/ambient_background.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/format.dart';
import '../../design/notify.dart';
import '../../design/status_island.dart';
import '../../providers/business_provider.dart';
import '../../services/low_stock_detection_service.dart';
import '../../services/managecare_api_client.dart';
import '../../shared_features/active_profile.dart';
import '../../shared_features/session/tenant_scope.dart';
import 'low_stock_math.dart';

/// Products at or below a threshold you choose (1 to 100 units), with health
/// statistics. Same service and numbers as the old screen. Edit opens the
/// product form and Reorder records a reorder request (both were "coming
/// soon" before). Bakery businesses also get the Freshness Tracker.
class LowStockV2Screen extends StatelessWidget {
  const LowStockV2Screen({super.key});
  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: Center(child: Text('No business selected')));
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
  final _service = LowStockDetectionService();
  List<LowStockProduct>? _products;
  LowStockSummary? _summary;
  String? _error;
  int _threshold = 10;
  bool _stats = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool get _bakery {
    final n = (context.read<BusinessProvider>().currentBusiness?.businessType ?? '').toString().toLowerCase();
    return n == 'bakery' || n == 'bakeryshop' || n == 'bakeshop';
  }

  Future<void> _load() async {
    final at = _threshold;
    try {
      final r = await Future.wait([
        _service.detectLowStockProducts(businessId: widget.businessId, threshold: at, sortByQuantity: true),
        _service.getLowStockSummary(businessId: widget.businessId, threshold: at),
      ]);
      if (!mounted || at != _threshold) return;
      setState(() {
        _products = r[0] as List<LowStockProduct>;
        _summary = r[1] as LowStockSummary;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load low stock products');
    }
  }

  Future<void> _reorder(LowStockProduct p) async {
    final ctl = TextEditingController(text: '${suggestedReorder(quantity: p.quantity, threshold: _threshold)}');
    final qty = await showManageSheet<int>(
      context,
      title: 'Reorder ${p.name}',
      builder: (ctx) {
        final t = AppTokens.of(ctx);
        final accent = activeProfile(ctx).accent;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('In stock: ${p.quantity} ${p.unit}', style: AppType.sans(size: 13, color: t.inkMuted)),
          const SizedBox(height: AppTokens.s12),
          ManageField(controller: ctl, accent: accent, label: 'Quantity to reorder', keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], mono: true, autofocus: true),
          const SizedBox(height: AppTokens.s16),
          TactilePressable(
            onTap: () {
              final v = int.tryParse(ctl.text.trim()) ?? 0;
              if (v > 0) Navigator.of(ctx).pop(v);
            },
            semanticLabel: 'Place reorder',
            child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Place reorder', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
          ),
        ]);
      },
    );
    ctl.dispose();
    if (qty == null || !mounted) return;
    try {
      await ManagecareApiClient.instance.post('/api/reorders/${widget.businessId}', body: {'product_id': p.id, 'product_name': p.name, 'quantity': qty, 'source': 'direct'});
      if (mounted) notify(context, 'Reorder placed', subtitle: '${p.name} · $qty', badge: 'STOCK', tone: IslandTone.ok);
    } catch (e) {
      if (mounted) notify(context, 'Could not place reorder', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final list = _products;
    final s = _summary;
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Stack(children: [
                Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
                    child: Row(children: [
                      ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                      Expanded(child: Text('Low stock', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                      ManageIconButton(tooltip: _stats ? 'Hide stats' : 'Show stats', icon: Icon(_stats ? Icons.bar_chart_rounded : Icons.visibility_outlined, color: t.ink), onPressed: () => setState(() => _stats = !_stats)),
                      ManageIconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: _load),
                    ]),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _load,
                      color: accent,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, _bakery ? 96 : AppTokens.s32),
                        children: [
                          ManageCard(
                            padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s8),
                            child: Column(children: [
                              Row(children: [
                                Expanded(child: Text('Stock threshold', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))),
                                Text('$_threshold units', style: AppType.mono(size: 14, weight: FontWeight.w800, color: accent)),
                              ]),
                              Slider(
                                value: _threshold.toDouble(),
                                min: 1,
                                max: 100,
                                divisions: 99,
                                label: '$_threshold',
                                activeColor: accent,
                                onChanged: (v) => setState(() => _threshold = clampThreshold(v)),
                                onChangeEnd: (_) => _load(),
                              ),
                            ]),
                          ),
                          if (_stats && s != null) ...[const SizedBox(height: AppTokens.s8), _Stats(summary: s)],
                          const SizedBox(height: AppTokens.s8),
                          if (list == null && _error != null)
                              Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(children: [
                                Text(_error!, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
                                const SizedBox(height: AppTokens.s12),
                                ManageChip(label: 'Retry', icon: Icons.refresh_rounded, on: true, accent: accent, onTap: _load),
                              ]))
                          else if (list == null)
                            for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: SkeletonBlock(height: 120))
                          else if (list.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(AppTokens.s32),
                              child: Column(children: [
                                Icon(Icons.check_circle_outline_rounded, size: 48, color: t.success),
                                const SizedBox(height: AppTokens.s12),
                                Text('No products below $_threshold units', textAlign: TextAlign.center, style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                                const SizedBox(height: AppTokens.s4),
                                Text('Raise the threshold to see more products.', textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
                              ]),
                            )
                          else
                            for (var i = 0; i < list.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                child: StaggerIn(
                                  index: i < 10 ? i : 0,
                                  child: _ProductCard(
                                    product: list[i],
                                    accent: accent,
                                    onEdit: () => Navigator.pushNamed(context, Routes.inventoryEdit, arguments: {'productId': list[i].id}).then((_) => _load()),
                                    onReorder: () => _reorder(list[i]),
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ]),
                if (_bakery)
                  Positioned(
                    left: AppTokens.s16,
                    right: AppTokens.s16,
                    bottom: AppTokens.s12,
                    child: TactilePressable(
                      onTap: () => Navigator.pushNamed(context, Routes.expiryTracker),
                      semanticLabel: 'Freshness tracker',
                      child: Container(
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: t.danger, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.event_busy_rounded, size: 18, color: t.onAccent),
                          const SizedBox(width: AppTokens.s8),
                          Text('Freshness tracker', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.summary});
  final LowStockSummary summary;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final (color, tone) = switch (healthLevel(summary.percentageLow)) {
      HealthLevel.critical => (t.danger, StatusTone.danger),
      HealthLevel.warning => (t.warning, StatusTone.warning),
      HealthLevel.caution => (t.info, StatusTone.info),
      HealthLevel.healthy => (t.success, StatusTone.success),
    };
    Widget tile(String l, String v) => Expanded(child: Column(children: [Text(v, style: AppType.mono(size: 18, weight: FontWeight.w800, color: t.ink)), Text(l, style: AppType.sans(size: 11, color: t.inkMuted))]));
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text('Stock health', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))),
          StatusChip(label: summary.healthStatus, tone: tone),
        ]),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          tile('Products', '${summary.totalProducts}'),
          tile('Low', '${summary.lowStockCount}'),
          tile('Out of stock', '${summary.criticalCount}'),
          tile('Cost at risk', formatNairaPrecise(summary.potentialLoss)),
        ]),
        const SizedBox(height: AppTokens.s12),
        ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, value: (summary.percentageLow / 100).clamp(0.0, 1.0), backgroundColor: t.line, valueColor: AlwaysStoppedAnimation<Color>(color))),
        const SizedBox(height: AppTokens.s8),
        Text('${summary.percentageLow.toStringAsFixed(1)}% of inventory is below the threshold', style: AppType.sans(size: 12, color: t.inkMuted)),
      ]),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.accent, required this.onEdit, required this.onReorder});
  final LowStockProduct product;
  final Color accent;
  final VoidCallback onEdit, onReorder;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final (label, tone) = switch (product.status) {
      StockStatus.outOfStock => ('Out of stock', StatusTone.danger),
      StockStatus.critical => ('Critical', StatusTone.danger),
      StockStatus.low => ('Low', StatusTone.warning),
      _ => ('OK', StatusTone.success),
    };
    Widget kv(String k, String v) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k, style: AppType.sans(size: 11, color: t.inkMuted)), Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 13, weight: FontWeight.w700, color: t.ink))]));
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink))),
          StatusChip(label: label, tone: tone),
        ]),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          kv('In stock', '${product.quantity} ${product.unit}'),
          kv('Reorder level', '${product.reorderLevel}'),
          kv('Cost', formatNairaPrecise(product.costPrice)),
          kv('Price', formatNairaPrecise(product.sellingPrice)),
        ]),
        const SizedBox(height: AppTokens.s8),
        Row(children: [
          kv('Supplier', product.supplier.isEmpty ? '-' : product.supplier),
          kv('Last restocked', product.formattedLastRestocked),
          kv('Loss value', formatNairaPrecise(product.potentialLoss)),
        ]),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          Expanded(child: TactilePressable(onTap: onReorder, semanticLabel: 'Reorder ${product.name}', child: Container(height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Reorder', style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.onAccent))))),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: TactilePressable(onTap: onEdit, semanticLabel: 'Edit ${product.name}', child: Container(height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)), child: Text('Edit product', style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.ink))))),
        ]),
      ]),
    );
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/constants/routes.dart';
import '../../data/repositories/procurement_repository.dart';
import '../../design/ambient_background.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/format.dart';
import '../../design/notify.dart';
import '../../design/status_island.dart';
import '../../providers/business_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../../providers/retail_provider.dart' show Product;
import '../../services/managecare_api_client.dart';
import '../../services/web_download.dart' as web_download;
import '../../shared_features/active_profile.dart';
import '../../shared_features/session/tenant_scope.dart';
import 'procurement/procurement_history_math.dart' show DateTimeRange2;
import 'product_details_math.dart';

/// One product: Overview, Sales (range, totals, records, CSV export) and
/// Procurement (totals and purchases). Pharmacy drugs (`pharmacy_` ids) get
/// their own simpler page. "Add to cart" and "favourite" did nothing before
/// and are gone; Edit now opens the product form.
class ProductDetailsV2Screen extends StatelessWidget {
  const ProductDetailsV2Screen({super.key, required this.productId});
  final String productId;
  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: Center(child: Text('No business selected')));
    return TenantScope(tenantId: id, child: productId.startsWith('pharmacy_') ? _Pharmacy(productId: productId) : _Body(businessId: id, productId: productId));
  }
}

enum _Tab { overview, sales, procurement }

class _Body extends StatefulWidget {
  const _Body({required this.businessId, required this.productId});
  final String businessId, productId;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  Map<String, dynamic>? _data;
  Product? _product;
  bool _missing = false;
  String? _error;
  _Tab _tab = _Tab.overview;
  DateTimeRange? _range;
  List<Map<String, dynamic>>? _sales;
  String? _salesError;
  List<Map<String, dynamic>>? _procs;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _range = DateTimeRange(start: now.subtract(const Duration(days: 30)), end: now);
    _load();
  }

  DateTimeRange2? get _range2 => _range == null ? null : DateTimeRange2(_range!.start, _range!.end);

  ProductRef get _ref => ProductRef(id: widget.productId, name: _product?.name ?? '', barcode: _product?.barcode);

  Future<void> _load() async {
    try {
      final d = await ManagecareApiClient.instance.get('/api/inventory/${widget.businessId}/${widget.productId}');
      if (!mounted) return;
      if (d is! Map) {
        setState(() => _missing = true);
        return;
      }
      final data = Map<String, dynamic>.from(d);
      setState(() {
        _data = data;
        _product = Product.fromJson(data);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _missing = true);
    }
  }

  Future<void> _loadSales() async {
    if (_sales != null) return;
    try {
      final r = await ManagecareApiClient.instance.get('/api/sales/${widget.businessId}', query: {'limit': 1000});
      final rows = ((r['data'] as List?) ?? []).cast<Map<String, dynamic>>();
      final norm = [for (final d in rows) {...d, 'createdAt': d['createdAt'] ?? d['created_at'], 'paymentMethod': d['paymentMethod'] ?? d['payment_method']}];
      if (mounted) setState(() => _sales = productSales(norm, _ref));
    } catch (e) {
      if (mounted) setState(() => _salesError = 'Failed to load sales history: $e');
    }
  }

  Future<void> _loadProcs() async {
    if (_procs != null) return;
    try {
      final rows = await ProcurementRepository().fetchProcurements(businessId: widget.businessId);
      if (mounted) setState(() => _procs = productProcurements(rows, widget.productId));
    } catch (_) {
      if (mounted) setState(() => _procs = const []);
    }
  }

  void _select(_Tab t) {
    setState(() => _tab = t);
    if (t == _Tab.sales) _loadSales();
    if (t == _Tab.procurement) _loadProcs();
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: _range);
    if (r != null && mounted) setState(() => _range = r);
  }

  Future<void> _export() async {
    final p = _product;
    final sales = _sales;
    if (p == null || sales == null) return;
    if (sales.isEmpty) return notify(context, 'No sales history found for this product', tone: IslandTone.info);
    try {
      final bytes = Uint8List.fromList(utf8.encode(salesCsv(sales, _ref)));
      final name = csvFileName(p.name);
      if (kIsWeb) {
        web_download.downloadBytes(bytes, name, 'text/csv');
      } else {
        await Share.shareXFiles([XFile.fromData(bytes, name: name, mimeType: 'text/csv')], text: 'Product sales history for ${p.name}');
      }
      if (mounted) notify(context, 'Sales history exported', subtitle: p.name, tone: IslandTone.ok);
    } catch (e) {
      if (mounted) notify(context, 'Failed to export', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final p = _product;
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
                  child: Row(children: [
                    ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                    Expanded(child: Text(p?.name ?? 'Product details', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                    if (p != null) ManageIconButton(tooltip: 'Edit product', icon: Icon(Icons.edit_outlined, color: t.ink), onPressed: () => Navigator.pushNamed(context, Routes.inventoryEdit, arguments: {'productId': widget.productId}).then((_) => _load())),
                  ]),
                ),
                Expanded(
                  child: _missing
                      ? Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.shopping_bag_outlined, size: 44, color: t.inkMuted),
                          const SizedBox(height: AppTokens.s12),
                          Text('Product not found', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                          const SizedBox(height: AppTokens.s12),
                          ManageChip(label: 'Go back', on: true, accent: accent, onTap: () => Navigator.of(context).maybePop()),
                        ])))
                      : p == null
                          ? Padding(padding: const EdgeInsets.all(AppTokens.s16), child: Column(children: const [SkeletonBlock(height: 160), SizedBox(height: AppTokens.s12), SkeletonBlock(height: 100)]))
                          : _content(t, accent, p),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(AppTokens t, Color accent, Product p) {
    final rows = _tab == _Tab.sales ? (_sales == null ? const <Map<String, dynamic>>[] : salesInRange(_sales!, _range2)) : const <Map<String, dynamic>>[];
    final procs = _tab == _Tab.procurement ? (_procs ?? const <Map<String, dynamic>>[]) : const <Map<String, dynamic>>[];
    final count = _tab == _Tab.sales ? rows.length : (_tab == _Tab.procurement ? procs.length : 0);
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Hero(product: p),
              const SizedBox(height: AppTokens.s12),
              Wrap(spacing: AppTokens.s8, children: [
                ManageChip(label: 'Overview', on: _tab == _Tab.overview, accent: accent, onTap: () => _select(_Tab.overview)),
                ManageChip(label: 'Sales', on: _tab == _Tab.sales, accent: accent, onTap: () => _select(_Tab.sales)),
                ManageChip(label: 'Procurement', on: _tab == _Tab.procurement, accent: accent, onTap: () => _select(_Tab.procurement)),
              ]),
              const SizedBox(height: AppTokens.s12),
              if (_tab == _Tab.overview) _overview(t, accent, p),
              if (_tab == _Tab.sales) ..._salesTop(t, accent),
              if (_tab == _Tab.procurement) ..._procTop(t),
            ]),
          ),
        ),
        if (_tab == _Tab.sales && _sales != null)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) => Padding(padding: const EdgeInsets.only(bottom: AppTokens.s8), child: _SaleRow(sale: rows[i], qty: saleQuantity(rows[i], _ref))),
                childCount: count,
              ),
            ),
          ),
        if (_tab == _Tab.procurement && _procs != null)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) => Padding(padding: const EdgeInsets.only(bottom: AppTokens.s8), child: _ProcRow(proc: procs[i], line: productLine(procs[i], widget.productId)!)),
                childCount: count,
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: AppTokens.s32)),
      ],
    );
  }

  Widget _overview(AppTokens t, Color accent, Product p) {
    final level = stockLevel(p.stock);
    final (label, color, tone) = switch (level) {
      StockLevel.ok => ('In stock', t.success, StatusTone.success),
      StockLevel.low => ('Low stock', t.warning, StatusTone.warning),
      StockLevel.out => ('Out of stock', t.danger, StatusTone.danger),
    };
    final bag = (_data?['bagWeightKg'] as num?) ?? 0;
    Widget row(String k, String v) => Padding(padding: const EdgeInsets.symmetric(vertical: AppTokens.s4), child: Row(children: [Expanded(child: Text(k, style: AppType.sans(size: 13, color: t.inkMuted))), Text(v, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ManageCard(
        padding: const EdgeInsets.all(AppTokens.s16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (p.category.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: AppTokens.s8), child: StatusChip(label: p.category, tone: StatusTone.neutral)),
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Selling price', style: AppType.sans(size: 12, color: t.inkMuted)), Text(formatNairaPrecise(p.price), style: AppType.mono(size: 20, weight: FontWeight.w800, color: t.success))])),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('Cost price', style: AppType.sans(size: 12, color: t.inkMuted)), Text(formatNairaPrecise(p.cost), style: AppType.mono(size: 16, color: t.ink))]),
          ]),
        ]),
      ),
      const SizedBox(height: AppTokens.s8),
      ManageCard(
        padding: const EdgeInsets.all(AppTokens.s16),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Current stock', style: AppType.sans(size: 12, color: t.inkMuted)), Text('${p.stock.toInt()} ${p.unit}', style: AppType.mono(size: 18, weight: FontWeight.w800, color: color))])),
          StatusChip(label: label, tone: tone),
        ]),
      ),
      const SizedBox(height: AppTokens.s12),
      Text('Product details', style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.ink)),
      row('Barcode', (p.barcode ?? '').isEmpty ? 'N/A' : p.barcode!),
      row('Unit', p.unit),
      if (bag > 0) row('Bag weight', '$bag kg'),
      row('Profit margin', '${profitMargin(p.price, p.cost).toStringAsFixed(1)}%'),
    ]);
  }

  List<Widget> _salesTop(AppTokens t, Color accent) {
    final sales = _sales;
    final st = sales == null ? null : salesStats(sales, _ref, _range2);
    final fmt = DateFormat('MMM dd');
    return [
      Row(children: [
        Expanded(child: ManageChip(label: _range == null ? 'Any date' : '${fmt.format(_range!.start)} – ${fmt.format(_range!.end)}', icon: Icons.date_range_rounded, on: _range != null, accent: accent, onTap: _pickRange)),
        if (_range != null) ManageIconButton(tooltip: 'Clear date range', icon: Icon(Icons.close_rounded, color: t.inkMuted), onPressed: () => setState(() => _range = null)),
        ManageIconButton(tooltip: 'Download sales history', icon: Icon(Icons.download_outlined, color: t.ink), onPressed: sales == null ? null : _export),
      ]),
      const SizedBox(height: AppTokens.s8),
      if (_salesError != null)
        Text(_salesError!, style: AppType.sans(size: 13, color: t.danger))
      else if (st == null)
        const SkeletonBlock(height: 90)
      else ...[
        Row(children: [
          Expanded(child: _Stat(label: 'Total sold', value: '${formatCount(st.units)} units', color: accent)),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: _Stat(label: 'Revenue', value: formatNairaPrecise(st.revenue), color: t.success)),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: _Stat(label: 'Margin', value: '${st.margin.toStringAsFixed(1)}%', color: t.info)),
        ]),
        const SizedBox(height: AppTokens.s4),
        Text('From ${st.records} sale record${st.records == 1 ? '' : 's'}', style: AppType.sans(size: 12, color: t.inkMuted)),
        const SizedBox(height: AppTokens.s12),
        if (sales!.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s16), child: Text('No sales records found for this product', style: AppType.sans(size: 14, color: t.inkMuted))))
        else if (salesInRange(sales, _range2).isEmpty) Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s16), child: Text('No sales records found in the selected range', style: AppType.sans(size: 14, color: t.inkMuted)))),
      ],
    ];
  }

  List<Widget> _procTop(AppTokens t) {
    final procs = _procs;
    if (procs == null) return const [SkeletonBlock(height: 90)];
    final st = procurementStats(procs, widget.productId);
    return [
      Row(children: [
        Expanded(child: _Stat(label: 'Procured', value: '${formatCount(st.units)} units', color: t.success)),
        const SizedBox(width: AppTokens.s8),
        Expanded(child: _Stat(label: 'Total cost', value: formatNairaPrecise(st.cost), color: t.warning)),
        const SizedBox(width: AppTokens.s8),
        Expanded(child: _Stat(label: 'Pending', value: '${st.pending} orders', color: t.info)),
      ]),
      const SizedBox(height: AppTokens.s12),
      if (procs.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s16), child: Text('No procurements found for this product', style: AppType.sans(size: 14, color: t.inkMuted)))),
    ];
  }
}

String formatCount(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

class _Hero extends StatelessWidget {
  const _Hero({required this.product});
  final Product product;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final url = product.imageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTokens.rCard),
      child: Container(
        height: 180,
        width: double.infinity,
        color: t.raised,
        child: url != null && url.isNotEmpty
            ? Image.network(url, fit: BoxFit.cover, cacheWidth: 800, errorBuilder: (_, __, ___) => Center(child: Text(product.emoji, style: const TextStyle(fontSize: 72))))
            : Center(child: Text(product.emoji, style: const TextStyle(fontSize: 72))),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.color});
  final String label, value;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: AppType.sans(size: 11, weight: FontWeight.w600, color: color)),
        const SizedBox(height: 2),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 14, weight: FontWeight.w800, color: t.ink)),
      ]),
    );
  }
}

class _SaleRow extends StatelessWidget {
  const _SaleRow({required this.sale, required this.qty});
  final Map<String, dynamic> sale;
  final double qty;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final total = (sale['finalAmount'] ?? sale['totalAmount'] ?? sale['total'] ?? 0) as num;
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s12),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Sale #${shortSaleId(sale['id'])}', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
            Text('${formatCount(qty)} units · ${DateFormat('MMM dd, yyyy').format(saleTime(sale))}', style: AppType.sans(size: 12, color: t.inkMuted)),
          ]),
        ),
        Text(formatNairaPrecise(total.toDouble()), style: AppType.mono(size: 14, weight: FontWeight.w800, color: t.ink)),
      ]),
    );
  }
}

class _ProcRow extends StatelessWidget {
  const _ProcRow({required this.proc, required this.line});
  final Map<String, dynamic> proc;
  final Map<String, dynamic> line;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final status = (proc['status'] ?? 'pending').toString();
    final qty = (line['quantity'] ?? 0) as num;
    final supplier = (proc['supplierName'] ?? '').toString();
    final inv = (proc['invoiceRef'] ?? '').toString();
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s12),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(supplier.isEmpty ? 'Unknown supplier' : supplier, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
            Text('Invoice ${inv.isNotEmpty ? inv : shortSaleId(proc['id'])} · ${formatCount(qty)} units · ${DateFormat('MMM dd, yyyy').format(parseWhen(proc['createdAt'] ?? proc['timestamp']))}', style: AppType.sans(size: 12, color: t.inkMuted)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(formatNairaPrecise(lineCostOf(line)), style: AppType.mono(size: 14, weight: FontWeight.w800, color: t.ink)),
          StatusChip(label: status.toUpperCase(), tone: status == 'received' ? StatusTone.success : StatusTone.warning),
        ]),
      ]),
    );
  }
}

class _Pharmacy extends StatelessWidget {
  const _Pharmacy({required this.productId});
  final String productId;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final bare = productId.replaceFirst('pharmacy_', '');
    Drug? drug;
    try {
      drug = Provider.of<PharmacyProvider>(context, listen: false).drugs.firstWhere((d) => d.id == bare);
    } catch (_) {}
    Widget row(String k, String v) => Padding(padding: const EdgeInsets.symmetric(vertical: AppTokens.s4), child: Row(children: [Expanded(child: Text(k, style: AppType.sans(size: 13, color: t.inkMuted))), Text(v, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))]));
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
                  child: Row(children: [
                    ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                    Expanded(child: Text(drug?.name ?? 'Product details', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                  ]),
                ),
                Expanded(
                  child: drug == null
                      ? Center(child: Text('Pharmacy product not found', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)))
                      : ListView(padding: const EdgeInsets.all(AppTokens.s16), children: [
                          Center(child: Text('💊', style: TextStyle(fontSize: 72, color: t.ink))),
                          const SizedBox(height: AppTokens.s12),
                          Text(formatNairaPrecise(drug.price.toDouble()), style: AppType.mono(size: 22, weight: FontWeight.w800, color: t.success)),
                          const SizedBox(height: AppTokens.s12),
                          Row(children: [
                            Expanded(child: _Stat(label: 'In stock', value: '${drug.stock}', color: t.success)),
                            const SizedBox(width: AppTokens.s8),
                            Expanded(child: _Stat(label: 'Expiry', value: DateFormat('MMM dd, yyyy').format(drug.expiry), color: t.warning)),
                          ]),
                          const SizedBox(height: AppTokens.s16),
                          Text('Details', style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.ink)),
                          row('Name', drug.name),
                          row('Batch', drug.batch),
                          row('Price', formatNairaPrecise(drug.price.toDouble())),
                          row('Stock', '${drug.stock}'),
                          row('Expiry', DateFormat('MMM dd, yyyy').format(drug.expiry)),
                          const SizedBox(height: AppTokens.s12),
                          Text('No purchase history available', style: AppType.sans(size: 13, color: t.inkMuted)),
                        ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

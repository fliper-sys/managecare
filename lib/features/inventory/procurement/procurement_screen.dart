import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart';
import '../../../core/utils/inventory_utils.dart';
import '../../../core/utils/worker_permissions.dart';
import '../../../data/repositories/inventory_repository_supabase.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/dashboard/owner/screens/procurement_history_screen.dart';
import '../../../presentation/dashboard/owner/screens/product_procurements_screen.dart';
import '../../../presentation/dashboard/owner/utils/procurement_filter_utils.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/connectivity_provider.dart';
import '../../../providers/pharmacy_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../services/barcode_service.dart';
import '../../../services/email_service.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import 'procurement_math.dart';
import 'procurement_submit.dart';

/// Procurement on v2. Same rules as the old `ProcurementScreen`: pick products,
/// set quantity, unit, cost, batch and expiry for each, then record one batch
/// with a supplier, invoice, reference image and (bakery) baker and sales rep.
/// Stock can still be nudged +1 / -1 / +10 from the card.
class ProcurementScreen extends StatelessWidget {
  const ProcurementScreen({super.key, this.showIngredientsOnly = false});
  final bool showIngredientsOnly;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id) ?? user?.businessId;
    final canAccess = auth.isOwnerUser || auth.isAdminUser || (user != null && WorkerPermissions.canAccessProcurementForUser(user.role, user.permissions));
    if (!canAccess) {
      return Scaffold(
        body: AmbientBackground(
          accent: activeProfile(context).accent,
          child: SafeArea(
            child: Column(children: [
              _Header(title: 'Procurement'),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.s24),
                    child: Text('Access denied: procurement access has not been granted to this worker.', textAlign: TextAlign.center, style: AppType.sans(size: 14, color: AppTokens.of(context).inkMuted)),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
    }
    if (id == null || id.isEmpty) return const Scaffold(body: Center(child: Text('No business selected')));
    return TenantScope(tenantId: id, child: _Body(businessId: id, ingredientsOnly: showIngredientsOnly));
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.trailing = const []});
  final String title;
  final List<Widget> trailing;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
      child: Row(children: [
        ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
        ...trailing,
      ]),
    );
  }
}

class _Body extends StatefulWidget {
  const _Body({required this.businessId, required this.ingredientsOnly});
  final String businessId;
  final bool ingredientsOnly;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _search = TextEditingController();
  List<Map<String, dynamic>>? _products;
  String? _error;
  String _query = '';
  String _category = 'All';
  Timer? _debounce;
  bool _submitting = false;
  final Map<String, ProcurementLine> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  bool get _bakery {
    final n = (context.read<BusinessProvider>().currentBusiness?.businessType ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return n == 'bakery' || n == 'bakeryshop' || n == 'bakeshop';
  }

  Future<void> _load() async {
    try {
      final rows = await InventoryRepositorySupabase().getInventory(widget.businessId);
      var list = procurementProducts(rows.whereType<Map>().map((r) => Map<String, dynamic>.from(r)));
      if (widget.ingredientsOnly) list = list.where(isIngredientInventoryItem).toList();
      final type = (context.read<BusinessProvider>().currentBusiness?.businessType ?? '');
      if (isPharmacyType(type)) {
        try {
          final drugs = Provider.of<PharmacyProvider>(context, listen: false).drugs;
          list = mergePharmacy(list, [for (final d in drugs) (id: '${d.id}', name: '${d.name}', price: (d.price as num).toDouble(), stock: d.stock as num)]);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _products = list;
        _error = null;
        // A refreshed catalogue replaces the stock the selected lines were built from.
        for (final k in _selected.keys.toList()) {
          final fresh = list.where((p) => '${p['id']}' == k);
          if (fresh.isNotEmpty) _selected[k]!.product
            ..clear()
            ..addAll(fresh.first);
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load products');
    }
  }

  Future<void> _refresh() async {
    _search.clear();
    setState(() {
      _query = '';
      _category = 'All';
    });
    await _load();
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _query = v);
    });
  }

  /// An exact barcode that belongs to exactly one product selects it.
  void _autoSelectBarcode(String code) {
    final hits = (_products ?? const []).where((p) => (p['barcode'] ?? '').toString() == code).toList();
    if (hits.length == 1) _toggle(hits.first, forceOn: true);
  }

  Future<void> _scan() async {
    try {
      final code = await BarcodeService().scanBarcode(context);
      if (code != null && code.isNotEmpty && mounted) {
        _search.text = code;
        setState(() => _query = code);
        _autoSelectBarcode(code);
      }
    } catch (e) {
      if (mounted) notify(context, 'Barcode scan failed', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _setStock(Map<String, dynamic> p, num next) async {
    if (next < 0) return;
    final id = p['id'] as String?;
    if (id == null) return;
    try {
      await ManagecareApiClient.instance.patch('/api/inventory/${widget.businessId}/$id/quantity', body: {'quantity': next});
      if (!mounted) return;
      setState(() => p['quantity'] = next);
      notify(context, '${p['name'] ?? 'Product'} updated', subtitle: 'Stock is now ${formatInventoryQuantity(next)}', tone: IslandTone.ok);
    } catch (e) {
      if (mounted) notify(context, 'Could not update ${p['name'] ?? 'product'}', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _toggle(Map<String, dynamic> p, {bool forceOn = false}) async {
    final key = '${p['id']}';
    if (_selected.containsKey(key) && !forceOn) {
      setState(() => _selected.remove(key));
      return;
    }
    final line = _selected.putIfAbsent(key, () => defaultLine(p));
    setState(() {});
    await _editLine(line);
  }

  Future<bool> _editLine(ProcurementLine line) async {
    final ok = await showManageSheet<bool>(context, title: (line.product['name'] ?? 'Item').toString(), builder: (_) => _ItemSheet(line: line));
    if (mounted) setState(() {});
    return ok == true;
  }

  Future<void> _openEdit(Map<String, dynamic> p) async {
    final id = '${p['id']}';
    if (id.startsWith('pharmacy_')) {
      notify(context, 'Edit in Pharmacy', subtitle: 'Drugs are edited from the pharmacy screens.', tone: IslandTone.info);
      return;
    }
    await Navigator.pushNamed(context, Routes.inventoryEdit, arguments: {'productId': id});
    if (mounted) _load();
  }

  Future<void> _submit() async {
    if (_selected.isEmpty || _submitting) return;
    final details = await showManageSheet<ProcurementDetails>(
      context,
      title: 'Confirm procurement',
      builder: (_) => _ConfirmSheet(
        lines: _selected,
        bakery: _bakery,
        businessId: widget.businessId,
        onEdit: _editLine,
        onChanged: () {
          if (mounted) setState(() {});
        },
      ),
    );
    if (details == null || _selected.isEmpty || !mounted) return;
    final business = context.read<BusinessProvider>().currentBusiness;
    final user = context.read<AuthProvider>().currentUser;
    setState(() => _submitting = true);
    final out = await ProcurementSubmitter.submit(
      actor: ProcurementActor(
        businessId: widget.businessId,
        businessName: business?.name,
        businessEmail: business?.email,
        ownerId: business?.ownerId,
        userId: user?.id,
        userName: user?.fullName,
        userEmail: user?.email,
        storeId: user?.storeId,
      ),
      lines: _selected.values.toList(),
      details: details,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (out.ok) {
      notify(context, 'Procurement recorded', subtitle: '${out.id} · ${out.itemCount} item${out.itemCount == 1 ? '' : 's'}', badge: 'STOCK', tone: IslandTone.ok);
      setState(_selected.clear);
      await _load();
    } else {
      notify(context, out.error ?? 'Error submitting procurement', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final all = _products;
    final cats = all == null ? const <String>['All'] : procurementCategories(all);
    if (!cats.contains(_category)) _category = 'All';
    final shown = all == null ? const <Map<String, dynamic>>[] : filterProcurement(all, query: _query, category: _category);
    final total = linesTotal(_selected.values);
    final online = context.watch<ConnectivityProvider>().isConnected;

    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Stack(children: [
                Column(children: [
                  _Header(title: widget.ingredientsOnly ? 'Ingredient procurement' : 'Procurement', trailing: [
                    ManageIconButton(tooltip: 'Scan barcode', icon: Icon(Icons.qr_code_scanner_rounded, color: t.ink), onPressed: _scan),
                    ManageIconButton(tooltip: 'Procurement history', icon: Icon(Icons.history_rounded, color: t.ink), onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProcurementHistoryScreen()))),
                    ManageIconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: _refresh),
                  ]),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
                    child: ManageField(controller: _search, accent: accent, hint: 'Search name, SKU or barcode', prefixIcon: Icons.search_rounded, onChanged: _onSearch, onSubmitted: _autoSelectBarcode),
                  ),
                  if (cats.length > 2)
                    SizedBox(
                      height: 44,
                      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16), children: [
                        for (final c in cats) ManageChip(label: c, on: c == _category, accent: accent, onTap: () => setState(() => _category = c)),
                      ]),
                    ),
                  if (!online)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s4, AppTokens.s16, 0),
                      child: Row(children: [
                        Icon(Icons.cloud_off_rounded, size: 16, color: t.warning),
                        const SizedBox(width: AppTokens.s8),
                        Expanded(child: Text('You are offline. Cached products are shown when available.', style: AppType.sans(size: 12, color: t.inkMuted))),
                      ]),
                    ),
                  Expanded(
                    child: all == null
                        ? (_error != null ? _Message(text: _error!, action: 'Retry', onAction: _load) : const _Skeleton())
                        : RefreshIndicator(
                            onRefresh: _refresh,
                            color: accent,
                            child: shown.isEmpty
                                ? ListView(children: [
                                    Padding(
                                      padding: const EdgeInsets.all(AppTokens.s32),
                                      child: Column(children: [
                                        Text('No products found', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                                        const SizedBox(height: AppTokens.s8),
                                        Text(online ? 'Try another search or category.' : 'You are offline. Procurement will show cached products when available.', textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
                                      ]),
                                    ),
                                  ])
                                : ListView.builder(
                                    physics: const AlwaysScrollableScrollPhysics(),
                                    padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, _selected.isEmpty ? AppTokens.s32 : 120),
                                    itemCount: shown.length,
                                    itemBuilder: (_, i) {
                                      final p = shown[i];
                                      final line = _selected['${p['id']}'];
                                      return Padding(
                                        padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                        child: StaggerIn(
                                          index: i < 12 ? i : 0,
                                          child: _ProductCard(
                                            product: p,
                                            line: line,
                                            accent: accent,
                                            onSelect: () => _toggle(p),
                                            onOpen: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProductProcurementsScreen(businessId: widget.businessId, productId: '${p['id']}', productName: (p['name'] ?? '').toString()))),
                                            onEdit: () => _openEdit(p),
                                            onEditLine: line == null ? null : () => _editLine(line),
                                            onStock: (n) => _setStock(p, n),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                          ),
                  ),
                ]),
                if (_selected.isNotEmpty)
                  Positioned(
                    left: AppTokens.s16,
                    right: AppTokens.s16,
                    bottom: AppTokens.s12,
                    child: ManageCard(
                      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s8, AppTokens.s8),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Text('${_selected.length} item${_selected.length == 1 ? '' : 's'} selected', style: AppType.sans(size: 13, color: t.inkMuted)),
                            Text(formatNairaPrecise(total), style: AppType.mono(size: 17, weight: FontWeight.w800, color: t.ink)),
                          ]),
                        ),
                        TactilePressable(
                          onTap: _submitting ? () {} : _submit,
                          semanticLabel: 'Submit procurement',
                          child: Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s24),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                            child: _submitting
                                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.onAccent))
                                : Text('Submit', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                          ),
                        ),
                      ]),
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

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.s24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
          if (action != null) ...[
            const SizedBox(height: AppTokens.s12),
            ManageChip(label: action!, icon: Icons.refresh_rounded, on: true, accent: activeProfile(context).accent, onTap: onAction ?? () {}),
          ],
        ]),
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) => ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppTokens.s16),
        itemCount: 6,
        itemBuilder: (_, __) => const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: SkeletonBlock(height: 92)),
      );
}

num _qtyOf(Map<String, dynamic> p) {
  final v = p['quantity'];
  return v is num ? v : (num.tryParse('$v') ?? 0);
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.line, required this.accent, required this.onSelect, required this.onOpen, required this.onEdit, required this.onStock, this.onEditLine});
  final Map<String, dynamic> product;
  final ProcurementLine? line;
  final Color accent;
  final VoidCallback onSelect, onOpen, onEdit;
  final VoidCallback? onEditLine;
  final ValueChanged<num> onStock;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final qty = _qtyOf(product);
    final min = product['min_stock_level'] ?? product['minStock'];
    final low = min is num && qty <= min;
    final emoji = (product['emoji'] ?? '').toString();
    final sel = line != null;
    final price = product['price'];
    final cost = product['cost'];
    return ManageCard(
      onTap: onOpen,
      semanticLabel: '${product['name']}, stock ${formatInventoryQuantity(qty)}',
      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s8, AppTokens.s8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (emoji.isNotEmpty && emoji.runes.length <= 2) ...[Text(emoji, style: const TextStyle(fontSize: 24)), const SizedBox(width: AppTokens.s12)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((product['name'] ?? 'Unnamed product').toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
              const SizedBox(height: 2),
              Text(
                [(product['category'] ?? '').toString(), if ((product['sku'] ?? '').toString().isNotEmpty) 'SKU ${product['sku']}', if ((product['barcode'] ?? '').toString().isNotEmpty) '${product['barcode']}'].where((s) => s.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.sans(size: 12, color: t.inkMuted),
              ),
            ]),
          ),
          if (low) const Padding(padding: EdgeInsets.only(right: AppTokens.s8), child: StatusChip(label: 'Low stock', tone: StatusTone.warning)),
          ManageChip(label: sel ? 'Selected' : 'Select', icon: sel ? Icons.check_rounded : Icons.add_rounded, on: sel, accent: accent, onTap: onSelect),
        ]),
        const SizedBox(height: AppTokens.s8),
        Wrap(spacing: AppTokens.s16, runSpacing: AppTokens.s4, children: [
          if (price is num) _metric(t, 'Price', formatNairaPrecise(price.toDouble())),
          if (cost is num) _metric(t, 'Cost', formatNairaPrecise(cost.toDouble())),
        ]),
        if (sel)
          Padding(
            padding: const EdgeInsets.only(top: AppTokens.s8),
            child: TactilePressable(
              onTap: onEditLine ?? () {},
              semanticLabel: 'Edit purchase line',
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTokens.s12),
                decoration: BoxDecoration(color: AppTokens.tint(accent, amount: 0.12), borderRadius: BorderRadius.circular(AppTokens.rRow)),
                child: Row(children: [
                  Expanded(child: Text('${formatInventoryQuantity(line!.quantity)} ${inventoryUnitLabel(line!.unit)} × ${formatNairaPrecise(line!.cost)}', style: AppType.mono(size: 13, color: t.ink))),
                  Text(formatNairaPrecise(line!.total), style: AppType.mono(size: 13, weight: FontWeight.w800, color: t.ink)),
                  const SizedBox(width: AppTokens.s8),
                  Icon(Icons.edit_outlined, size: 16, color: t.inkMuted),
                ]),
              ),
            ),
          ),
        Row(children: [
          Expanded(child: Text('Stock ${formatInventoryQuantity(qty)}', style: AppType.mono(size: 14, weight: FontWeight.w800, color: qty <= 0 ? t.danger : t.ink))),
          ManageIconButton(tooltip: 'Remove one', icon: Icon(Icons.remove_rounded, color: t.ink), onPressed: qty > 0 ? () => onStock(qty - 1) : null),
          ManageIconButton(tooltip: 'Add one', icon: Icon(Icons.add_rounded, color: t.ink), onPressed: () => onStock(qty + 1)),
          TactilePressable(
            onTap: () => onStock(qty + 10),
            semanticLabel: 'Add ten',
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12, vertical: AppTokens.s12), child: Text('+10', style: AppType.sans(size: 14, weight: FontWeight.w800, color: accent))),
          ),
          ManageIconButton(tooltip: 'Edit product', icon: Icon(Icons.edit_note_rounded, color: t.inkMuted), onPressed: onEdit),
        ]),
      ]),
    );
  }

  Widget _metric(AppTokens t, String label, String value) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text('$label ', style: AppType.sans(size: 12, color: t.inkMuted)),
        Text(value, style: AppType.mono(size: 12, weight: FontWeight.w700, color: t.ink)),
      ]);
}

/// Quantity, unit, cost, bag weight, batch and expiry for one line.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet({required this.line});
  final ProcurementLine line;
  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late final TextEditingController _qty, _cost, _bag, _batch;
  late String _unit;
  DateTime? _expiry;
  String? _error;

  ProcurementLine get l => widget.line;
  String get _base => canonicalizeInventoryUnit((l.product['unit'] ?? '').toString());

  @override
  void initState() {
    super.initState();
    _qty = TextEditingController(text: formatInventoryQuantity(l.quantity));
    _cost = TextEditingController(text: l.cost == l.cost.roundToDouble() ? l.cost.toStringAsFixed(0) : l.cost.toString());
    _bag = TextEditingController(text: (l.bagWeightKg > 0 ? l.bagWeightKg : 50).toString().replaceAll(RegExp(r'\.0$'), ''));
    _batch = TextEditingController(text: l.batchLabel);
    _unit = l.unit;
    _expiry = l.expiry;
  }

  @override
  void dispose() {
    _qty.dispose();
    _cost.dispose();
    _bag.dispose();
    _batch.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _expiry ?? now.add(const Duration(days: 30)), firstDate: now, lastDate: now.add(const Duration(days: 3650)));
    if (d != null && mounted) setState(() => _expiry = d);
  }

  void _save() {
    final q = num.tryParse(_qty.text.trim());
    final c = double.tryParse(_cost.text.trim().replaceAll(',', ''));
    if (q == null || q <= 0) return setState(() => _error = 'Enter a quantity above zero');
    if (c == null || c < 0) return setState(() => _error = 'Enter a valid cost');
    final bag = double.tryParse(_bag.text.trim()) ?? 0;
    if (_unit == 'bag' && bag <= 0) return setState(() => _error = 'Enter the bag weight in kg');
    l
      ..quantity = q
      ..cost = c
      ..unit = _unit
      ..bagWeightKg = _unit == 'bag' ? bag : l.bagWeightKg
      ..batchLabel = _batch.text.trim()
      ..expiry = _expiry;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final units = {...getCompatibleProcurementUnits(_base), _unit}.toList();
    final notes = unitNotes(selected: _unit, base: _base);
    const dec = TextInputType.numberWithOptions(decimal: true);
    final decimals = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      ManageField(controller: _qty, accent: accent, label: 'Quantity to add', keyboardType: dec, inputFormatters: decimals, mono: true),
      const SizedBox(height: AppTokens.s12),
      Text('Unit', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
      const SizedBox(height: AppTokens.s4),
      Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s4, children: [
        for (final u in units) ManageChip(label: inventoryUnitLabel(u), on: u == _unit, accent: accent, onTap: () => setState(() => _unit = u)),
      ]),
      if (notes.tonToKg) _note(t, '1 ton = 1,000 kg. Stock is added in kg.') else if (notes.convertCost) _note(t, 'Stock is added in ${inventoryUnitLabel(_base)}. The cost below is per ${inventoryUnitLabel(_unit)} and is converted for you.'),
      const SizedBox(height: AppTokens.s12),
      ManageField(controller: _cost, accent: accent, label: 'Cost per ${inventoryUnitLabel(_unit)}', prefixText: '₦', keyboardType: dec, inputFormatters: decimals, mono: true),
      if (_unit == 'bag') ...[
        const SizedBox(height: AppTokens.s12),
        ManageField(controller: _bag, accent: accent, label: 'Bag weight', suffixText: 'kg', keyboardType: dec, inputFormatters: decimals, mono: true),
      ],
      const SizedBox(height: AppTokens.s12),
      ManageField(controller: _batch, accent: accent, label: 'Batch label (optional)'),
      const SizedBox(height: AppTokens.s12),
      Row(children: [
        Expanded(child: ManageChip(label: _expiry == null ? 'Set expiry date' : 'Expires ${DateFormat('dd MMM yyyy').format(_expiry!)}', icon: Icons.event_outlined, on: _expiry != null, accent: accent, onTap: _pickExpiry)),
        if (_expiry != null) ManageIconButton(tooltip: 'Clear expiry', icon: Icon(Icons.close_rounded, color: t.inkMuted), onPressed: () => setState(() => _expiry = null)),
      ]),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text(_error!, style: AppType.sans(size: 13, color: t.danger))),
      const SizedBox(height: AppTokens.s16),
      TactilePressable(
        onTap: _save,
        semanticLabel: 'Save item',
        child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Save item', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
      ),
    ]);
  }

  Widget _note(AppTokens t, String s) => Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text(s, style: AppType.sans(size: 12, color: t.inkMuted)));
}

/// Review lines, reference image, supplier, invoice, and bakery staff.
class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({required this.lines, required this.bakery, required this.businessId, required this.onEdit, required this.onChanged});
  final Map<String, ProcurementLine> lines;
  final bool bakery;
  final String businessId;
  final Future<bool> Function(ProcurementLine) onEdit;
  final VoidCallback onChanged;
  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
  final _invoice = TextEditingController();
  String? _supplierId, _supplierName;
  String? _bakerId, _bakerName, _salesId, _salesName;
  String? _imageUrl, _imageError;
  bool _uploading = false;
  List<Map<String, dynamic>> _workers = const [];

  @override
  void initState() {
    super.initState();
    final sup = context.read<RetailProvider>().suppliers;
    if (sup.isNotEmpty) {
      _supplierId = sup.first.id;
      _supplierName = sup.first.name;
    }
    if (widget.bakery) _loadWorkers();
  }

  @override
  void dispose() {
    _invoice.dispose();
    super.dispose();
  }

  Future<void> _loadWorkers() async {
    try {
      final r = await ManagecareApiClient.instance.get('/api/workers/${widget.businessId}', query: {'limit': 100});
      final rows = ((r['data'] as List?) ?? []).cast<Map<String, dynamic>>();
      if (mounted) setState(() => _workers = rows);
    } catch (_) {}
  }

  Future<void> _pickImage() async {
    if (_uploading) return;
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (x == null) return;
      setState(() {
        _uploading = true;
        _imageError = null;
      });
      final url = await EmailService().uploadBytes(await x.readAsBytes(), x.name);
      if (!mounted) return;
      setState(() {
        _uploading = false;
        if (url == null) {
          _imageError = 'Upload failed';
        } else {
          _imageUrl = '$url?t=${DateTime.now().millisecondsSinceEpoch}';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _uploading = false;
          _imageError = 'Error: $e';
        });
      }
    }
  }

  Future<void> _pickSupplier() async {
    final sup = context.read<RetailProvider>().suppliers;
    await showActionSheet(context, title: 'Supplier', items: [
      for (final s in sup) ActionSheetItem(icon: Icons.local_shipping_outlined, label: s.name, onTap: () => setState(() {
            _supplierId = s.id;
            _supplierName = s.name;
          })),
    ]);
  }

  Future<void> _pickWorker(String title, bool Function(Map<String, dynamic>) test, void Function(String?, String?) set) async {
    final opts = _workers.where(test).toList();
    await showActionSheet(context, title: title, items: [
      ActionSheetItem(icon: Icons.block_rounded, label: 'None', onTap: () => setState(() => set(null, null))),
      for (final w in opts) ActionSheetItem(icon: Icons.person_outline_rounded, label: workerName(w), onTap: () => setState(() => set('${w['id']}', workerName(w)))),
    ]);
  }

  void _confirm() {
    final inv = _invoice.text.trim();
    Navigator.of(context).pop(ProcurementDetails(supplierId: _supplierId, supplierName: _supplierName, invoiceRef: inv.isEmpty ? null : inv, referenceImageUrl: _imageUrl, bakerId: _bakerId, bakerName: _bakerName, salesRepId: _salesId, salesRepName: _salesName));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final suppliers = context.read<RetailProvider>().suppliers;
    final entries = widget.lines.entries.toList();
    final total = linesTotal(widget.lines.values);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Increase stock for ${entries.length} item${entries.length == 1 ? '' : 's'} and record this procurement.', style: AppType.sans(size: 14, color: t.inkMuted)),
      const SizedBox(height: AppTokens.s12),
      for (final e in entries) _lineRow(t, accent, e.key, e.value),
      Align(alignment: Alignment.centerRight, child: Text('Total ${formatNairaPrecise(total)}', style: AppType.mono(size: 15, weight: FontWeight.w800, color: t.ink))),
      const SizedBox(height: AppTokens.s16),
      Text('Reference image (optional)', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
      const SizedBox(height: AppTokens.s4),
      if (_imageUrl != null)
        Padding(
          padding: const EdgeInsets.only(bottom: AppTokens.s8),
          child: ClipRRect(borderRadius: BorderRadius.circular(AppTokens.rRow), child: Image.network(_imageUrl!, height: 120, width: double.infinity, fit: BoxFit.cover, cacheWidth: 600, errorBuilder: (_, __, ___) => SizedBox(height: 120, child: Center(child: Icon(Icons.broken_image_outlined, color: t.inkFaint))))),
        ),
      ManageChip(label: _uploading ? 'Uploading…' : (_imageUrl != null ? 'Image added · change' : 'Select reference image'), icon: _imageUrl != null ? Icons.check_circle_outline : Icons.photo_library_outlined, on: _imageUrl != null, accent: accent, onTap: _pickImage),
      if (_imageError != null) Padding(padding: const EdgeInsets.only(top: AppTokens.s4), child: Text(_imageError!, style: AppType.sans(size: 12, color: t.danger))),
      const SizedBox(height: AppTokens.s16),
      if (suppliers.isNotEmpty) ...[
        _picker(t, 'Supplier (optional)', _supplierName ?? 'Choose', Icons.local_shipping_outlined, _pickSupplier),
        const SizedBox(height: AppTokens.s12),
      ],
      ManageField(controller: _invoice, accent: accent, label: 'Invoice / reference (optional)'),
      if (widget.bakery) ...[
        const SizedBox(height: AppTokens.s12),
        _picker(t, 'Baker (optional)', _bakerName ?? 'None', Icons.bakery_dining_outlined, () => _pickWorker('Baker', isBakerWorker, (i, n) {
              _bakerId = i;
              _bakerName = n;
            })),
        const SizedBox(height: AppTokens.s12),
        _picker(t, 'Sales rep (optional)', _salesName ?? 'None', Icons.badge_outlined, () => _pickWorker('Sales rep', isSalesRepWorker, (i, n) {
              _salesId = i;
              _salesName = n;
            })),
      ],
      const SizedBox(height: AppTokens.s16),
      TactilePressable(
        onTap: _uploading ? () {} : _confirm,
        semanticLabel: 'Confirm and record',
        child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Record procurement', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
      ),
    ]);
  }

  Widget _lineRow(AppTokens t, Color accent, String key, ProcurementLine l) {
    final expiry = l.expiry;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: ManageCard(
        padding: const EdgeInsets.fromLTRB(AppTokens.s12, AppTokens.s8, AppTokens.s4, AppTokens.s8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((l.product['name'] ?? 'Unnamed product').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
              Text(
                '${formatInventoryQuantity(l.quantity)} ${inventoryUnitLabel(l.unit)} × ${formatNairaPrecise(l.cost)} = ${formatNairaPrecise(l.total)}'
                '${l.batchLabel.trim().isNotEmpty ? ' · Batch ${l.batchLabel.trim()}' : ''}'
                '${expiry != null ? ' · Expires ${DateFormat('dd MMM yyyy').format(expiry)}' : ''}',
                style: AppType.sans(size: 12, color: t.inkMuted),
              ),
            ]),
          ),
          ManageIconButton(tooltip: 'Edit', icon: Icon(Icons.edit_outlined, color: t.ink), onPressed: () async {
            await widget.onEdit(l);
            if (mounted) setState(() {});
          }),
          ManageIconButton(tooltip: 'Remove', icon: Icon(Icons.delete_outline_rounded, color: t.danger), onPressed: () {
            widget.lines.remove(key);
            widget.onChanged();
            if (widget.lines.isEmpty) {
              Navigator.of(context).pop();
            } else {
              setState(() {});
            }
          }),
        ]),
      ),
    );
  }

  Widget _picker(AppTokens t, String label, String value, IconData icon, VoidCallback onTap) => TactilePressable(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
          decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)),
          child: Row(children: [
            Icon(icon, size: 18, color: t.inkMuted),
            const SizedBox(width: AppTokens.s12),
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: AppType.sans(size: 11, color: t.inkMuted)),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
            ])),
            Icon(Icons.unfold_more_rounded, size: 18, color: t.inkFaint),
          ]),
        ),
      );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/routes.dart';
import '../../data/repositories/inventory_repository_supabase.dart';
import '../../design/ambient_background.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/format.dart';
import '../../design/notify.dart';
import '../../design/status_island.dart';
import '../../presentation/inventory/screens/low_stock_products_screen.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../../providers/retail_provider.dart';
import '../../services/barcode_service.dart';
import '../../services/inventory_export_service.dart';
import '../../shared_features/active_profile.dart';
import '../../shared_features/session/tenant_scope.dart';
import 'bakery/workflow_screen.dart';
import 'inventory_alerts_screen.dart';
import 'inventory_list_math.dart';

/// Inventory list on v2. Same data, actions and rules as the old
/// `InventoryListScreen`: scan, alerts, export (CSV/PDF), distributor
/// discounts, assign to store, edit, delete with undo, bakery ingredients and
/// resupply, procurement and add.
class InventoryScreen extends StatelessWidget {
  const InventoryScreen(
      {super.key, this.showIngredientsOnly = false, this.initialCategory});
  final bool showIngredientsOnly;
  final String? initialCategory;

  @override
  Widget build(BuildContext context) {
    final id =
        context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty)
      return const Scaffold(body: Center(child: Text('No business selected')));
    return TenantScope(
        tenantId: id,
        child: _Body(
            businessId: id,
            ingredientsOnly: showIngredientsOnly,
            initialCategory: initialCategory));
  }
}

class _Body extends StatefulWidget {
  const _Body(
      {required this.businessId,
      required this.ingredientsOnly,
      this.initialCategory});
  final String businessId;
  final bool ingredientsOnly;
  final String? initialCategory;
  @override
  State<_Body> createState() => _BodyState();
}

class _Undo {
  _Undo(this.label, this.run);
  final String label;
  final Future<void> Function() run;
}

class _BodyState extends State<_Body> {
  final _repo = InventoryRepositorySupabase();
  final _search = TextEditingController();
  List<InvItem>? _items;
  String? _error;
  String _category = 'All';
  InvStatus? _status;
  InvSort _sort = InvSort.name;
  String _query = '';
  _Undo? _undo;
  Timer? _undoTimer;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory ??
        (widget.ingredientsOnly ? 'Ingredient' : 'All');
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _undoTimer?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  bool get _bakery => isBakeryType(context
      .read<BusinessProvider>()
      .currentBusiness
      ?.businessType
      ?.toString());
  bool get _owner => context.read<AuthProvider>().currentUser?.isOwner == true;

  Future<void> _load() async {
    try {
      final storeId = context.read<AuthProvider>().currentUser?.storeId;
      final data =
          await _repo.getInventory(widget.businessId, storeId: storeId);
      final items = [
        for (final d in data)
          if (d is Map<String, dynamic>) invItem(d)
      ];
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Error loading inventory: $e';
        });
      }
    }
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  List<InvItem> _shown(List<InvItem> all) => sortInv(
        filterInv(all,
            query: _query,
            category: _category,
            status: _status,
            ingredientsOnly: widget.ingredientsOnly,
            hideIngredients: hidesIngredients(
                bakery: _bakery, ingredientsOnly: widget.ingredientsOnly)),
        _sort,
      );

  bool get _filtered =>
      _query.isNotEmpty || _category != 'All' || _status != null;

  Future<void> _scan() async {
    try {
      final code = await BarcodeService().scanBarcode(context);
      if (code != null && code.isNotEmpty && mounted) {
        _search.text = code;
        setState(() => _query = code);
        notify(context, 'Scanned',
            subtitle: code, badge: 'SCAN', tone: IslandTone.info);
      }
    } catch (e) {
      if (mounted)
        notify(context, 'Scan error', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _export(List<InvItem> all, List<InvItem> shown) async {
    final rows = exportRows(all: all, shown: shown, filtered: _filtered);
    if (rows.isEmpty) {
      notify(context, 'No inventory items available to export',
          tone: IslandTone.info);
      return;
    }
    final asPdf = await showManageSheet<bool>(
      context,
      title: 'Export inventory',
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text(
            'Exports the ${rows.length} item${rows.length == 1 ? '' : 's'} currently listed.',
            style: AppType.sans(size: 13, color: AppTokens.of(ctx).inkMuted)),
        const SizedBox(height: AppTokens.s12),
        _sheetRow(ctx, Icons.table_chart_outlined, 'CSV',
            () => Navigator.of(ctx).pop(false)),
        _sheetRow(ctx, Icons.picture_as_pdf_outlined, 'PDF',
            () => Navigator.of(ctx).pop(true)),
      ]),
    );
    if (asPdf == null || !mounted) return;
    final name =
        context.read<BusinessProvider>().currentBusiness?.name ?? 'Manage Care';
    try {
      final r = asPdf
          ? await InventoryExportService.exportPdf(
              items: rows, businessName: name, fileBaseName: 'Inventory')
          : await InventoryExportService.exportCsv(
              items: rows, businessName: name, fileBaseName: 'Inventory');
      if (mounted)
        notify(context,
            'Exported ${rows.length} item${rows.length == 1 ? '' : 's'}',
            subtitle: r.fileName, badge: asPdf ? 'PDF' : 'CSV');
    } catch (e) {
      if (mounted)
        notify(context, 'Failed to export inventory',
            subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Widget _sheetRow(
      BuildContext ctx, IconData icon, String label, VoidCallback onTap) {
    final t = AppTokens.of(ctx);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: SizedBox(
          height: 52,
          child: Row(children: [
            Icon(icon, color: t.ink),
            const SizedBox(width: AppTokens.s12),
            Text(label,
                style: AppType.sans(
                    size: 15, weight: FontWeight.w700, color: t.ink))
          ])),
    );
  }

  Future<void> _assignToStore() async {
    final stores = context.read<RetailProvider>().stores;
    if (stores.isEmpty) {
      notify(context, 'No stores configured', tone: IslandTone.info);
      return;
    }
    final picked = await showManageSheet<String>(
      context,
      title: 'Assign all inventory to a store',
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        for (final s in stores)
          _sheetRow(ctx, Icons.storefront_outlined, s.name,
              () => Navigator.of(ctx).pop(s.id)),
      ]),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    try {
      final n =
          await _repo.assignAllInventoryToStore(widget.businessId, picked);
      if (!mounted) return;
      notify(context, 'Assigned $n items to store', badge: 'DONE');
      _load();
    } catch (e) {
      if (mounted)
        notify(context, 'Migration failed',
            subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _distributor(InvItem item) async {
    if (!_owner) {
      notify(context, 'Only owners can save distributor discounts',
          tone: IslandTone.warn);
      return;
    }
    if (item.id.startsWith('pharmacy_')) {
      notify(
          context, 'Preset discounts are only available for inventory products',
          tone: IslandTone.warn);
      return;
    }
    final cur = distributorOf(item.raw);
    final disc = TextEditingController(text: cur.discount.toString());
    final price = TextEditingController(text: cur.price?.toString() ?? '');
    final accent = activeProfile(context).accent;
    final ok = await showManageDialog<bool>(
      context,
      title: 'Distributor discount',
      message: 'Default distributor discount or fixed price for ${item.name}.',
      accent: accent,
      body: Column(mainAxisSize: MainAxisSize.min, children: [
        ManageField(
            controller: price,
            label: 'Discount price (optional)',
            prefixText: '₦',
            mono: true,
            accent: accent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        const SizedBox(height: AppTokens.s8),
        ManageField(
            controller: disc,
            label: 'Discount %',
            mono: true,
            accent: accent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true)),
      ]),
      actions: const [
        DialogAction('Cancel', false),
        DialogAction('Save', true, primary: true)
      ],
    );
    final entry = parseDistributor(disc.text, price.text);
    disc.dispose();
    price.dispose();
    if (ok != true || !mounted) return;
    if (entry.error != null) {
      notify(context, entry.error!, tone: IslandTone.warn);
      return;
    }
    try {
      await _repo.updateInventory(item.id, {
        'businessId': widget.businessId,
        'distributorDiscountPercent': entry.discount,
        'distributorPrice': entry.price
      });
      await _load();
      if (!mounted) return;
      notify(
          context,
          entry.price == null
              ? '${entry.discount.toStringAsFixed(0)}% distributor discount saved'
              : 'Distributor price ${formatNairaPrecise(entry.price!)} saved',
          badge: 'SAVED');
      await context.read<RetailProvider>().loadProducts(forceRefresh: true);
    } catch (e) {
      if (mounted)
        notify(context, 'Failed to save distributor discount',
            subtitle: '$e', tone: IslandTone.warn);
    }
  }

  void _offerUndo(String label, Future<void> Function() run) {
    _undoTimer?.cancel();
    setState(() => _undo = _Undo(label, run));
    _undoTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _undo = null);
    });
  }

  Future<void> _runUndo() async {
    final u = _undo;
    if (u == null) return;
    _undoTimer?.cancel();
    setState(() => _undo = null);
    try {
      await u.run();
      await _load();
    } catch (e) {
      if (mounted)
        notify(context, 'Restore failed',
            subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _delete(InvItem item) async {
    final ok = await showManageDialog<bool>(
      context,
      title: 'Delete product?',
      message:
          '"${item.name}" will be removed. You can undo for a few seconds.',
      accent: activeProfile(context).accent,
      actions: const [
        DialogAction('Cancel', false),
        DialogAction('Delete', true, destructive: true)
      ],
    );
    if (ok != true || !mounted) return;
    if (widget.businessId.isEmpty && !item.id.startsWith('pharmacy_')) {
      notify(context, 'Failed to delete: no business context',
          tone: IslandTone.warn);
      return;
    }
    try {
      if (item.id.startsWith('pharmacy_')) {
        final drugId = item.id.replaceFirst('pharmacy_', '');
        final pharm = context.read<PharmacyProvider>();
        Drug? backup;
        try {
          backup = pharm.drugs.firstWhere((d) => d.id == drugId);
        } catch (_) {
          backup = null;
        }
        await pharm.removeDrug(drugId,
            persist: true, businessId: widget.businessId);
        if (backup != null) {
          final drug = backup;
          _offerUndo(
              item.name,
              () async => pharm.addDrug(drug,
                  persist: true, businessId: widget.businessId));
        }
      } else {
        final original = Map<String, dynamic>.from(item.raw)
          ..['businessId'] = widget.businessId
          ..['id'] = item.id;
        try {
          final user = context.read<AuthProvider>().currentUser;
          await _repo.addHistoryEntry(widget.businessId, item.id, {
            'action': 'deleted',
            'performedBy': user?.id ?? '',
            'performedByName': user?.fullName ?? user?.email ?? '',
            'details': {'name': item.name, 'sku': item.sku},
          });
        } catch (_) {
          // The history entry is best effort, as before.
        }
        await _repo.deleteInventoryForBusiness(widget.businessId, item.id);
        _offerUndo(item.name, () => _repo.syncInventoryToFirestore(original));
      }
      await _load();
    } catch (e) {
      if (mounted)
        notify(context, 'Failed to delete',
            subtitle: '$e', tone: IslandTone.warn);
    }
  }

  void _more(InvItem item) {
    showActionSheet(context, title: item.name, items: [
      ActionSheetItem(
          icon: Icons.info_outline_rounded,
          label: 'Details',
          onTap: () => Navigator.pushNamed(context, Routes.productDetails,
              arguments: {'productId': item.id}).then((_) => _load())),
      ActionSheetItem(
          icon: Icons.edit_outlined,
          label: 'Edit',
          onTap: () => Navigator.pushNamed(context, Routes.inventoryEdit,
              arguments: {'productId': item.id}).then((_) => _load())),
      ActionSheetItem(
          icon: Icons.local_shipping_outlined,
          label: 'Distributor discount',
          onTap: () => _distributor(item)),
      if (_bakery && item.isIngredient)
        ActionSheetItem(
            icon: Icons.shopping_cart_checkout,
            label: 'Resupply',
            onTap: () => Navigator.pushNamed(context, Routes.bakeryResupply,
                arguments: {'ingredientId': item.id})),
      ActionSheetItem(
          icon: Icons.delete_outline_rounded,
          label: 'Delete',
          onTap: () => _delete(item)),
    ]);
  }

  void _overflow(List<InvItem> all, List<InvItem> shown) {
    final business = context.read<BusinessProvider>().currentBusiness;
    showActionSheet(context, title: 'Inventory', items: [
      ActionSheetItem(
          icon: Icons.warning_rounded,
          label: 'Inventory alerts',
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const InventoryAlertsV2Screen()))),
      ActionSheetItem(
          icon: Icons.file_download_outlined,
          label: 'Export CSV or PDF',
          onTap: () => _export(all, shown)),
      ActionSheetItem(
          icon: Icons.storefront_outlined,
          label: 'Distributor sales report',
          onTap: () =>
              Navigator.pushNamed(context, Routes.distributorSalesReport)),
      ActionSheetItem(
          icon: Icons.move_to_inbox_outlined,
          label: 'Assign all inventory to a store',
          onTap: _assignToStore),
      if (business != null && business.businessType == 'restaurant')
        ActionSheetItem(
            icon: Icons.menu_book,
            label: 'Open menu',
            onTap: () => Navigator.pushNamed(context, Routes.restaurantMenu)),
    ]);
  }

  Future<void> _sortSheet() async {
    final picked = await showManageSheet<InvSort>(
      context,
      title: 'Sort by',
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        _sheetRow(ctx, Icons.sort_by_alpha_rounded, 'Name',
            () => Navigator.of(ctx).pop(InvSort.name)),
        _sheetRow(ctx, Icons.payments_outlined, 'Price, highest first',
            () => Navigator.of(ctx).pop(InvSort.price)),
        _sheetRow(ctx, Icons.inventory_2_outlined, 'Stock, highest first',
            () => Navigator.of(ctx).pop(InvSort.stock)),
      ]),
    );
    if (picked != null && mounted) setState(() => _sort = picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final all = _items;
    final visibleAll = all == null
        ? const <InvItem>[]
        : filterInv(all,
            ingredientsOnly: widget.ingredientsOnly,
            hideIngredients: hidesIngredients(
                bakery: _bakery, ingredientsOnly: widget.ingredientsOnly));
    final shown = all == null ? const <InvItem>[] : _shown(all);
    final counts = invCounts(visibleAll);
    final cats = invCategories(visibleAll);
    if (!cats.contains(_category)) _category = 'All';
    final owner = _owner;
    final title = widget.ingredientsOnly ? 'Ingredients' : 'Inventory';
    final addLabel = widget.ingredientsOnly ? 'Add ingredient' : 'Add product';

    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: Stack(children: [
            Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
                child: Row(children: [
                  ManageIconButton(
                      tooltip: 'Back',
                      icon: Icon(Icons.arrow_back_rounded, color: t.ink),
                      onPressed: () => Navigator.of(context).maybePop()),
                  Expanded(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.sans(
                              size: 20,
                              weight: FontWeight.w800,
                              color: t.ink))),
                  ManageIconButton(
                      tooltip: 'Scan barcode',
                      icon: Icon(Icons.qr_code_scanner_rounded, color: t.ink),
                      onPressed: _scan),
                  ManageIconButton(
                      tooltip: 'More',
                      icon: Icon(Icons.more_horiz_rounded, color: t.ink),
                      onPressed: () => _overflow(visibleAll, shown)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
                child: ManageField(
                    controller: _search,
                    accent: accent,
                    hint: 'Search name, barcode or SKU',
                    prefixIcon: Icons.search_rounded,
                    onChanged: _onSearch),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                    children: [
                      ManageChip(
                          label: 'All',
                          count: counts.total,
                          on: _status == null,
                          accent: accent,
                          onTap: () => setState(() => _status = null)),
                      ManageChip(
                          label: 'Low',
                          count: counts.low,
                          on: _status == InvStatus.low,
                          accent: accent,
                          onTap: () => setState(() => _status =
                              _status == InvStatus.low ? null : InvStatus.low)),
                      ManageChip(
                          label: 'Out',
                          count: counts.out,
                          on: _status == InvStatus.out,
                          accent: accent,
                          onTap: () => setState(() => _status =
                              _status == InvStatus.out ? null : InvStatus.out)),
                      ManageChip(
                          label: switch (_sort) {
                            InvSort.name => 'Sort: name',
                            InvSort.price => 'Sort: price',
                            InvSort.stock => 'Sort: stock'
                          },
                          icon: Icons.swap_vert_rounded,
                          on: _sort != InvSort.name,
                          accent: accent,
                          onTap: _sortSheet),
                    ]),
              ),
              if (cats.length > 2)
                SizedBox(
                  height: 44,
                  child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding:
                          const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                      children: [
                        for (final c in cats)
                          ManageChip(
                              label: c,
                              on: c == _category,
                              accent: accent,
                              onTap: () => setState(() => _category = c)),
                      ]),
                ),
              if (_bakery && widget.ingredientsOnly)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppTokens.s16, AppTokens.s4, AppTokens.s16, 0),
                  child: Row(children: [
                    Expanded(
                        child: _pill(
                            t,
                            accent,
                            Icons.history,
                            'Requests & history',
                            () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                    builder: (_) =>
                                        const BakeryWorkflowV2Screen())))),
                    const SizedBox(width: AppTokens.s8),
                    Expanded(
                        child: _pill(
                            t,
                            accent,
                            Icons.shopping_cart_checkout,
                            'Bakery resupply',
                            () => Navigator.pushNamed(
                                context, Routes.bakeryResupply),
                            filled: true)),
                  ]),
                ),
              Expanded(
                child: all == null
                    ? (_error != null
                        ? _message(t, _error!, action: 'Retry', onAction: _load)
                        : const _Skeleton())
                    : RefreshIndicator(
                        onRefresh: _load,
                        color: accent,
                        child: shown.isEmpty
                            ? ListView(children: [
                                Padding(
                                  padding: const EdgeInsets.all(AppTokens.s32),
                                  child: Column(children: [
                                    Text(
                                        all.isEmpty
                                            ? 'No products found'
                                            : 'Nothing matches',
                                        style: AppType.sans(
                                            size: 16,
                                            weight: FontWeight.w800,
                                            color: t.ink)),
                                    const SizedBox(height: AppTokens.s8),
                                    Text(
                                        all.isEmpty
                                            ? 'Tap "$addLabel" to create your first one.'
                                            : 'Try another search or clear the filters.',
                                        textAlign: TextAlign.center,
                                        style: AppType.sans(
                                            size: 14, color: t.inkMuted)),
                                  ]),
                                ),
                              ])
                            : ListView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(
                                    AppTokens.s16,
                                    AppTokens.s8,
                                    AppTokens.s16,
                                    110),
                                itemCount: shown.length,
                                itemBuilder: (_, i) => Padding(
                                  padding: const EdgeInsets.only(
                                      bottom: AppTokens.s8),
                                  child: StaggerIn(
                                      index: i < 12 ? i : 0,
                                      child: _Row(
                                          item: shown[i],
                                          onTap: () => Navigator.pushNamed(
                                                  context,
                                                  Routes.productDetails,
                                                  arguments: {
                                                    'productId': shown[i].id
                                                  }).then((_) => _load()),
                                          onMore: () => _more(shown[i]))),
                                ),
                              ),
                      ),
              ),
            ]),
            Positioned(
              left: AppTokens.s16,
              right: AppTokens.s16,
              bottom: AppTokens.s12,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (_undo != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppTokens.s8),
                    child: ManageCard(
                      padding: const EdgeInsets.fromLTRB(AppTokens.s16,
                          AppTokens.s4, AppTokens.s4, AppTokens.s4),
                      child: Row(children: [
                        Expanded(
                            child: Text('Deleted ${_undo!.label}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.sans(size: 14, color: t.ink))),
                        TactilePressable(
                            onTap: _runUndo,
                            semanticLabel: 'Undo delete',
                            child: Padding(
                                padding: const EdgeInsets.all(AppTokens.s12),
                                child: Text('Undo',
                                    style: AppType.sans(
                                        size: 14,
                                        weight: FontWeight.w800,
                                        color: accent)))),
                      ]),
                    ),
                  ),
                Row(children: [
                  if (owner) ...[
                    Expanded(
                        child: _pill(
                            t,
                            accent,
                            Icons.shopping_bag_outlined,
                            'Procurement',
                            () => Navigator.pushNamed(
                                    context, Routes.procurement, arguments: {
                                  'showIngredientsOnly': widget.ingredientsOnly
                                }).then((_) => _load()),
                            tall: true)),
                    const SizedBox(width: AppTokens.s8),
                  ],
                  Expanded(
                      child: _pill(
                          t,
                          accent,
                          Icons.add_rounded,
                          addLabel,
                          () => Navigator.pushNamed(
                                  context, Routes.inventoryAdd, arguments: {
                                'ingredientOnlyMode': widget.ingredientsOnly
                              }).then((_) => _load()),
                          filled: true,
                          tall: true)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _message(AppTokens t, String text,
          {String? action, VoidCallback? onAction}) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.s24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text,
                textAlign: TextAlign.center,
                style: AppType.sans(size: 14, color: t.inkMuted)),
            if (action != null) ...[
              const SizedBox(height: AppTokens.s12),
              _pill(t, activeProfile(context).accent, Icons.refresh_rounded,
                  action, onAction ?? () {},
                  filled: true)
            ],
          ]),
        ),
      );

  Widget _pill(AppTokens t, Color accent, IconData icon, String label,
          VoidCallback onTap,
          {bool filled = false, bool tall = false}) =>
      TactilePressable(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          height: tall ? 52 : 44,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
          decoration: BoxDecoration(
              color: filled ? accent : t.raised,
              borderRadius: BorderRadius.circular(AppTokens.rControl),
              border: filled ? null : Border.all(color: t.line)),
          child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: filled ? t.onAccent : t.ink),
                const SizedBox(width: AppTokens.s8),
                Flexible(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.sans(
                            size: 14,
                            weight: FontWeight.w800,
                            color: filled ? t.onAccent : t.ink))),
              ]),
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.onTap, required this.onMore});
  final InvItem item;
  final VoidCallback onTap, onMore;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final status = invStatus(item.quantity, item.min);
    final (label, tone) = switch (status) {
      InvStatus.out => ('Out of stock', StatusTone.danger),
      InvStatus.low => ('${invQty(item.quantity)} left', StatusTone.warning),
      InvStatus.ok => ('${invQty(item.quantity)} in stock', StatusTone.success),
    };
    return ManageCard(
      onTap: onTap,
      semanticLabel: '${item.name}, $label',
      padding: const EdgeInsets.fromLTRB(
          AppTokens.s16, AppTokens.s12, AppTokens.s4, AppTokens.s12),
      child: Row(children: [
        Text(item.emoji, style: const TextStyle(fontSize: 26)),
        const SizedBox(width: AppTokens.s12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.sans(
                    size: 15, weight: FontWeight.w700, color: t.ink)),
            const SizedBox(height: 2),
            Row(children: [
              Text(formatNairaPrecise(item.price),
                  style: AppType.mono(size: 13, color: t.inkMuted)),
              const SizedBox(width: AppTokens.s8),
              Flexible(
                  child: Text(
                      [
                        if (item.sku.isNotEmpty) item.sku,
                        item.isPharmacy ? 'Pharmacy' : item.category
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.sans(size: 12, color: t.inkFaint))),
            ]),
          ]),
        ),
        const SizedBox(width: AppTokens.s8),
        StatusChip(label: label, tone: tone),
        ManageIconButton(
            tooltip: 'Actions for ${item.name}',
            icon: Icon(Icons.more_vert_rounded, color: t.inkMuted),
            onPressed: onMore),
      ]),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppTokens.s16),
        children: [
          for (var i = 0; i < 7; i++)
            const Padding(
                padding: EdgeInsets.only(bottom: AppTokens.s8),
                child: SkeletonBlock(height: 64, radius: AppTokens.rCard))
        ],
      );
}

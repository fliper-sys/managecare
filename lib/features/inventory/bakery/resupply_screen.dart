import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/repositories/inventory_repository_supabase.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/workers_provider.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import 'resupply_math.dart';
import 'workflow_screen.dart';

/// Issue ingredients to a baker: pick items and quantities, choose the baker,
/// record expected and actual production, and send it for manager approval.
/// Same repository calls as the old screen.
class BakeryResupplyV2Screen extends StatelessWidget {
  const BakeryResupplyV2Screen({super.key, this.initialIngredientId});
  final String? initialIngredientId;
  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: Center(child: Text('No business selected')));
    return TenantScope(tenantId: id, child: _Body(businessId: id, initialIngredientId: initialIngredientId));
  }
}

typedef _Submission = ({String bakerId, String bakerName, double expected, double actual, String notes});

class _Body extends StatefulWidget {
  const _Body({required this.businessId, this.initialIngredientId});
  final String businessId;
  final String? initialIngredientId;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _repo = InventoryRepositorySupabase();
  final _search = TextEditingController();
  final Map<String, CartLine> _cart = {};
  List<Map<String, dynamic>> _ingredients = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final store = context.read<AuthProvider>().currentUser?.storeId;
      final data = await _repo.getInventory(widget.businessId, storeId: store);
      final list = data.whereType<Map<String, dynamic>>().where(isIngredientItem).map((e) => Map<String, dynamic>.from(e)).toList();
      if (!mounted) return;
      setState(() {
        _ingredients = list;
        _loading = false;
      });
      final want = widget.initialIngredientId;
      if (want != null && want.isNotEmpty) {
        final hit = list.where((i) => '${i['id']}' == want);
        if (hit.isNotEmpty) setState(() => addToCart(_cart, hit.first, 1.0));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load ingredients: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _ask(Map<String, dynamic> item) async {
    final available = availableOf(item);
    final unit = (item['unit'] ?? 'pcs').toString();
    final ctl = TextEditingController(text: '1');
    final qty = await showManageSheet<double>(
      context,
      title: 'Add ${item['name'] ?? 'item'}',
      builder: (ctx) {
        final t = AppTokens.of(ctx);
        final accent = activeProfile(ctx).accent;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('Available: ${formatAmount(available)} $unit', style: AppType.sans(size: 13, color: t.inkMuted)),
          const SizedBox(height: AppTokens.s12),
          ManageField(controller: ctl, accent: accent, label: 'Quantity ($unit)', keyboardType: const TextInputType.numberWithOptions(decimal: true), mono: true, autofocus: true),
          const SizedBox(height: AppTokens.s16),
          TactilePressable(
            onTap: () => Navigator.of(ctx).pop(double.tryParse(ctl.text.trim()) ?? 0.0),
            semanticLabel: 'Add to resupply cart',
            child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Add to cart', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
          ),
        ]);
      },
    );
    ctl.dispose();
    if (qty == null || !mounted) return;
    switch (checkAdd(available: available, inCart: inCart(_cart, item), quantity: qty)) {
      case AddCheck.invalid:
        notify(context, 'Enter a valid quantity', tone: IslandTone.warn);
      case AddCheck.exceeds:
        notify(context, 'Quantity exceeds available stock', subtitle: 'Already in cart: ${formatAmount(inCart(_cart, item))}', tone: IslandTone.warn);
      case AddCheck.ok:
        setState(() => addToCart(_cart, item, qty));
    }
  }

  Future<void> _review() async {
    final workers = bakeryWorkers(context.read<WorkersProvider>().workers);
    final res = await showManageSheet<_Submission>(
      context,
      title: 'Resupply cart',
      builder: (_) => _CartSheet(cart: _cart, workers: workers, businessId: widget.businessId, repo: _repo, onChanged: () {
        if (mounted) setState(() {});
      }),
    );
    if (res == null || !mounted) return;
    await _send(res);
  }

  Future<void> _send(_Submission s) async {
    if (_cart.isEmpty || _sending) return;
    final user = context.read<AuthProvider>().currentUser;
    setState(() => _sending = true);
    try {
      await _repo.createBakeryResupplyRequests(
        businessId: widget.businessId,
        items: resupplyItems(_cart.values),
        bakerId: s.bakerId,
        bakerName: s.bakerName,
        notes: s.notes,
        performedById: user?.id,
        performedByName: user?.fullName ?? user?.email,
        expectedProductionAmount: s.expected,
        actualProductionAmount: s.actual,
        productionUnit: 'pcs',
      );
      if (!mounted) return;
      notify(context, 'Resupply sent for approval', subtitle: s.bakerName, badge: 'STOCK', tone: IslandTone.ok);
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const BakeryWorkflowV2Screen()));
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        notify(context, 'Failed to record resupply', subtitle: '$e', tone: IslandTone.warn);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final shown = searchIngredients(_ingredients, _query);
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
                      Expanded(child: Text('Bakery resupply', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                      ManageIconButton(tooltip: 'Pending requests and history', icon: Icon(Icons.history_rounded, color: t.ink), onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BakeryWorkflowV2Screen()))),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
                    child: ManageField(controller: _search, accent: accent, hint: 'Search ingredients', prefixIcon: Icons.search_rounded, onChanged: (v) => setState(() => _query = v)),
                  ),
                  Expanded(
                    child: _loading
                        ? ListView.builder(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(AppTokens.s16), itemCount: 6, itemBuilder: (_, __) => const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: SkeletonBlock(height: 72)))
                        : _error != null
                            ? Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Text(_error!, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
                                const SizedBox(height: AppTokens.s12),
                                ManageChip(label: 'Retry', icon: Icons.refresh_rounded, on: true, accent: accent, onTap: _load),
                              ])))
                            : RefreshIndicator(
                                onRefresh: _load,
                                color: accent,
                                child: shown.isEmpty
                                    ? ListView(children: [Padding(padding: const EdgeInsets.all(AppTokens.s32), child: Center(child: Text('No ingredients found', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink))))])
                                    : ListView.builder(
                                        physics: const AlwaysScrollableScrollPhysics(),
                                        padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s4, AppTokens.s16, _cart.isEmpty ? AppTokens.s32 : 100),
                                        itemCount: shown.length,
                                        itemBuilder: (_, i) {
                                          final it = shown[i];
                                          final avail = availableOf(it);
                                          final unit = (it['unit'] ?? 'pcs').toString();
                                          final mine = inCart(_cart, it);
                                          return Padding(
                                            padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                            child: ManageCard(
                                              onTap: avail <= 0 ? null : () => _ask(it),
                                              semanticLabel: 'Add ${it['name']}',
                                              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s8, AppTokens.s12),
                                              child: Row(children: [
                                                Expanded(
                                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                    Text((it['name'] ?? 'Unnamed').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                                                    Text('${(it['sku'] ?? '').toString().isEmpty ? '' : 'SKU ${it['sku']} · '}${formatAmount(avail)} $unit available', style: AppType.sans(size: 12, color: avail <= 0 ? t.danger : t.inkMuted)),
                                                  ]),
                                                ),
                                                if (mine > 0) Padding(padding: const EdgeInsets.only(right: AppTokens.s8), child: StatusChip(label: '${formatAmount(mine)} in cart', tone: StatusTone.info)),
                                                ManageIconButton(tooltip: 'Add ${it['name']}', icon: Icon(Icons.add_circle_outline_rounded, color: avail <= 0 ? t.inkFaint : accent), onPressed: avail <= 0 ? null : () => _ask(it)),
                                              ]),
                                            ),
                                          );
                                        },
                                      ),
                              ),
                  ),
                ]),
                if (_cart.isNotEmpty)
                  Positioned(
                    left: AppTokens.s16,
                    right: AppTokens.s16,
                    bottom: AppTokens.s12,
                    child: TactilePressable(
                      onTap: _sending ? () {} : _review,
                      semanticLabel: 'Review resupply cart',
                      child: Container(
                        height: 56,
                        padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                        child: Row(children: [
                          Expanded(child: Text('${_cart.length} item${_cart.length == 1 ? '' : 's'} in cart', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
                          if (_sending) SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.onAccent)) else Text('Review & assign', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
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

/// The cart, the baker, planned and actual output, notes and the baker's
/// recent assignments.
class _CartSheet extends StatefulWidget {
  const _CartSheet({required this.cart, required this.workers, required this.businessId, required this.repo, required this.onChanged});
  final Map<String, CartLine> cart;
  final List<Map<String, dynamic>> workers;
  final String businessId;
  final InventoryRepositorySupabase repo;
  final VoidCallback onChanged;
  @override
  State<_CartSheet> createState() => _CartSheetState();
}

class _CartSheetState extends State<_CartSheet> {
  final _expected = TextEditingController(text: '0');
  final _actual = TextEditingController(text: '0');
  final _notes = TextEditingController();
  String? _bakerId, _bakerName;
  List<Map<String, dynamic>> _history = const [];
  bool _loadingHistory = false;
  String? _error;

  @override
  void dispose() {
    _expected.dispose();
    _actual.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickBaker() async {
    await showActionSheet(context, title: 'Baker', items: [
      for (final w in widget.workers) ActionSheetItem(icon: Icons.bakery_dining_outlined, label: workerLabel(w).isEmpty ? 'Unnamed' : workerLabel(w), onTap: () => _chooseBaker(w)),
    ]);
  }

  Future<void> _chooseBaker(Map<String, dynamic> w) async {
    final id = (w['id'] ?? '').toString();
    setState(() {
      _bakerId = id;
      _bakerName = workerLabel(w);
      _history = const [];
      _loadingHistory = id.isNotEmpty;
    });
    if (id.isEmpty) return;
    try {
      final h = await widget.repo.fetchBakeryResupplies(businessId: widget.businessId, bakerId: id, limit: 6);
      if (mounted && _bakerId == id) {
        setState(() {
          _history = h.cast<Map<String, dynamic>>();
          _loadingHistory = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  void _submit() {
    if (widget.cart.isEmpty) return setState(() => _error = 'Add items to the resupply cart first');
    if (_bakerId == null || _bakerId!.isEmpty) return setState(() => _error = 'Select a baker to assign the resupply');
    Navigator.of(context).pop((bakerId: _bakerId!, bakerName: _bakerName ?? '', expected: double.tryParse(_expected.text.trim()) ?? 0.0, actual: double.tryParse(_actual.text.trim()) ?? 0.0, notes: _notes.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    const dec = TextInputType.numberWithOptions(decimal: true);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      for (final e in widget.cart.entries.toList())
        Row(children: [
          Expanded(child: Text('${e.value.item['name'] ?? 'Item'} · ${formatAmount(e.value.quantity)} ${e.value.item['unit'] ?? 'pcs'}', style: AppType.sans(size: 14, color: t.ink))),
          ManageIconButton(tooltip: 'Remove', icon: Icon(Icons.remove_circle_outline_rounded, color: t.danger), onPressed: () {
            widget.cart.remove(e.key);
            widget.onChanged();
            if (widget.cart.isEmpty) {
              Navigator.of(context).pop();
            } else {
              setState(() {});
            }
          }),
        ]),
      const SizedBox(height: AppTokens.s12),
      TactilePressable(
        onTap: widget.workers.isEmpty ? () {} : _pickBaker,
        semanticLabel: 'Select baker',
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
          decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)),
          child: Row(children: [
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Baker', style: AppType.sans(size: 11, color: t.inkMuted)),
              Text(_bakerName ?? 'Select baker', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
            ])),
            Icon(Icons.unfold_more_rounded, size: 18, color: t.inkFaint),
          ]),
        ),
      ),
      if (widget.workers.isEmpty) Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text('Add bakery workers in the workers section before creating a resupply.', style: AppType.sans(size: 13, color: t.danger))),
      const SizedBox(height: AppTokens.s12),
      Row(children: [
        Expanded(child: ManageField(controller: _expected, accent: accent, label: 'Expected output', keyboardType: dec, mono: true)),
        const SizedBox(width: AppTokens.s8),
        Expanded(child: ManageField(controller: _actual, accent: accent, label: 'Actual output', keyboardType: dec, mono: true)),
      ]),
      const SizedBox(height: AppTokens.s12),
      ManageField(controller: _notes, accent: accent, label: 'Notes (optional)'),
      if (_bakerId != null && _bakerId!.isNotEmpty) ...[
        const SizedBox(height: AppTokens.s12),
        Text('Previous assignments for ${_bakerName ?? 'selected baker'}', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
        const SizedBox(height: AppTokens.s4),
        if (_loadingHistory)
          Text('Loading…', style: AppType.sans(size: 13, color: t.inkMuted))
        else if (_history.isEmpty)
          Text('No previous assignments found yet.', style: AppType.sans(size: 13, color: t.inkMuted))
        else
          for (final a in _history)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s4),
              child: Row(children: [
                Expanded(child: Text('${a['productionItemName'] ?? a['inventoryName'] ?? 'Assignment'} · expected ${formatAmount(((a['expectedProductionAmount'] as num?) ?? 0).toDouble())}, actual ${formatAmount(((a['actualProductionAmount'] as num?) ?? 0).toDouble())}', style: AppType.sans(size: 12, color: t.ink))),
                Text(assignmentDate(a['createdAt']), style: AppType.sans(size: 12, color: t.inkMuted)),
              ]),
            ),
      ],
      if (_error != null) Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text(_error!, style: AppType.sans(size: 13, color: t.danger))),
      const SizedBox(height: AppTokens.s16),
      TactilePressable(
        onTap: _submit,
        semanticLabel: 'Complete resupply',
        child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Complete resupply', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
      ),
    ]);
  }
}

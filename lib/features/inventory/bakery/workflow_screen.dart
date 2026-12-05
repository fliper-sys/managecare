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
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import 'item_picker.dart';
import 'workflow_math.dart';

/// Bakery requests: resupply and spoilage awaiting approval, decided history,
/// and reporting spoilage or damage. Managers approve or reject; anyone can
/// edit a pending resupply. Same repository calls as the old screen.
class BakeryWorkflowV2Screen extends StatelessWidget {
  const BakeryWorkflowV2Screen({super.key});
  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: Center(child: Text('No business selected')));
    return TenantScope(tenantId: id, child: _Body(businessId: id));
  }
}

enum _Tab { pending, history, spoilage }

class _Body extends StatefulWidget {
  const _Body({required this.businessId});
  final String businessId;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _repo = InventoryRepositorySupabase();
  bool _loading = true;
  String? _error;
  _Tab _tab = _Tab.pending;
  List<Map<String, dynamic>> _pendingResupply = [], _pendingSpoilage = [], _resupplyHistory = [], _spoilageHistory = [], _inventory = [];
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool get _canApprove {
    final u = context.read<AuthProvider>().currentUser;
    return canApproveRole(u?.role ?? '', isOwner: u?.isOwner == true);
  }

  Future<void> _load() async {
    setState(() {
      _loading = _pendingResupply.isEmpty && _spoilageHistory.isEmpty && _resupplyHistory.isEmpty;
      _error = null;
    });
    try {
      final v = await Future.wait([
        _repo.fetchBakeryResupplies(businessId: widget.businessId, status: 'pending'),
        _repo.fetchBakerySpoilage(businessId: widget.businessId, status: 'pending'),
        _repo.fetchBakeryResupplies(businessId: widget.businessId),
        _repo.fetchBakerySpoilage(businessId: widget.businessId),
        _repo.getInventory(widget.businessId),
      ]);
      if (!mounted) return;
      setState(() {
        _pendingResupply = v[0] as List<Map<String, dynamic>>;
        _pendingSpoilage = v[1] as List<Map<String, dynamic>>;
        _resupplyHistory = v[2] as List<Map<String, dynamic>>;
        _spoilageHistory = v[3] as List<Map<String, dynamic>>;
        _inventory = v[4].whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load bakery inventory requests: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _decide(String id, {required bool spoilage, required String decision}) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      if (spoilage) {
        await _repo.decideBakerySpoilage(businessId: widget.businessId, recordId: id, decision: decision);
      } else {
        await _repo.decideBakeryResupply(businessId: widget.businessId, requestId: id, decision: decision);
      }
      if (!mounted) return;
      notify(context, decision == 'approved' ? 'Request approved' : 'Request rejected', subtitle: decision == 'approved' ? 'Inventory updated' : '', tone: decision == 'approved' ? IslandTone.ok : IslandTone.info);
      await _load();
    } catch (e) {
      if (mounted) notify(context, 'Could not $decision request', subtitle: '$e', tone: IslandTone.warn);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _edit(Map<String, dynamic> r) async {
    final res = await showManageSheet<({String id, double qty, String notes})>(context, title: 'Edit pending resupply', builder: (_) => _EditSheet(request: r, inventory: _inventory));
    if (res == null || !mounted) return;
    try {
      await _repo.updateBakeryResupply(
        businessId: widget.businessId,
        requestId: r['id'].toString(),
        inventoryId: res.id,
        quantity: res.qty,
        bakerId: r['bakerId']?.toString(),
        bakerName: r['bakerName']?.toString(),
        notes: res.notes,
        expectedProductionAmount: r['expectedProductionAmount'] as num? ?? 0,
        actualProductionAmount: r['actualProductionAmount'] as num? ?? 0,
      );
      if (!mounted) return;
      notify(context, 'Pending resupply updated', tone: IslandTone.ok);
      await _load();
    } catch (e) {
      if (mounted) notify(context, 'Failed to edit resupply', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _spoil() async {
    if (_inventory.isEmpty) return notify(context, 'No inventory products are available', tone: IslandTone.info);
    final res = await showManageSheet<({String id, double qty, String reason, String notes})>(context, title: 'Report spoilage or damage', builder: (_) => _SpoilSheet(inventory: _inventory));
    if (res == null || !mounted) return;
    try {
      await _repo.createBakerySpoilage(businessId: widget.businessId, inventoryId: res.id, quantity: res.qty, reason: res.reason, notes: res.notes);
      if (!mounted) return;
      notify(context, 'Spoilage submitted for approval', tone: IslandTone.ok);
      await _load();
    } catch (e) {
      if (mounted) notify(context, 'Failed to submit spoilage', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final approve = _canApprove;
    final pendingCount = _pendingResupply.length + _pendingSpoilage.length;
    final List<Widget> cards = switch (_tab) {
      _Tab.pending => [
          for (final r in _pendingResupply) _RecordCard(record: r, spoilage: false, busy: _busy.contains('${r['id']}'), canApprove: approve, onEdit: () => _edit(r), onDecide: (d) => _decide('${r['id']}', spoilage: false, decision: d)),
          for (final r in _pendingSpoilage) _RecordCard(record: r, spoilage: true, busy: _busy.contains('${r['id']}'), canApprove: approve, onDecide: (d) => _decide('${r['id']}', spoilage: true, decision: d)),
        ],
      _Tab.history => [
          _heading(t, 'Resupply decisions'),
          for (final r in resolved(_resupplyHistory)) _RecordCard(record: r, spoilage: false, busy: false, canApprove: false),
          _heading(t, 'Spoilage decisions'),
          for (final r in resolved(_spoilageHistory)) _RecordCard(record: r, spoilage: true, busy: false, canApprove: false),
        ],
      _Tab.spoilage => [
          for (final r in _spoilageHistory) _RecordCard(record: r, spoilage: true, busy: _busy.contains('${r['id']}'), canApprove: approve, onDecide: stateOf(r) == RecordState.pending ? (d) => _decide('${r['id']}', spoilage: true, decision: d) : null),
        ],
    };
    final empty = _tab == _Tab.pending && cards.isEmpty;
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
                    Expanded(child: Text('Bakery requests', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                    ManageIconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: _load),
                  ]),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16), children: [
                    ManageChip(label: 'Pending', count: pendingCount, on: _tab == _Tab.pending, accent: accent, onTap: () => setState(() => _tab = _Tab.pending)),
                    ManageChip(label: 'History', on: _tab == _Tab.history, accent: accent, onTap: () => setState(() => _tab = _Tab.history)),
                    ManageChip(label: 'Spoilage', on: _tab == _Tab.spoilage, accent: accent, onTap: () => setState(() => _tab = _Tab.spoilage)),
                  ]),
                ),
                if (_tab == _Tab.spoilage)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 0),
                    child: TactilePressable(
                      onTap: _spoil,
                      semanticLabel: 'Record spoilage or damage',
                      child: Container(height: 48, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Record spoilage or damage', style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.onAccent))),
                    ),
                  ),
                Expanded(
                  child: _loading
                      ? ListView.builder(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(AppTokens.s16), itemCount: 4, itemBuilder: (_, __) => const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: SkeletonBlock(height: 110)))
                      : _error != null
                          ? Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(_error!, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
                              const SizedBox(height: AppTokens.s12),
                              ManageChip(label: 'Retry', icon: Icons.refresh_rounded, on: true, accent: accent, onTap: _load),
                            ])))
                          : RefreshIndicator(
                              onRefresh: _load,
                              color: accent,
                              child: empty
                                  ? ListView(children: [Padding(padding: const EdgeInsets.all(AppTokens.s32), child: Center(child: Text('No requests awaiting approval', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink))))])
                                  : ListView.builder(
                                      physics: const AlwaysScrollableScrollPhysics(),
                                      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s32),
                                      itemCount: cards.length,
                                      itemBuilder: (_, i) => Padding(padding: const EdgeInsets.only(bottom: AppTokens.s8), child: cards[i]),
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

  Widget _heading(AppTokens t, String s) => Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text(s, style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.inkMuted)));
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.record, required this.spoilage, required this.busy, required this.canApprove, this.onDecide, this.onEdit});
  final Map<String, dynamic> record;
  final bool spoilage, busy, canApprove;
  final void Function(String decision)? onDecide;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final state = stateOf(record);
    final tone = switch (state) { RecordState.pending => StatusTone.warning, RecordState.approved => StatusTone.success, RecordState.rejected => StatusTone.danger, RecordState.other => StatusTone.neutral };
    final pending = state == RecordState.pending;
    Widget btn(String label, VoidCallback? onTap, {bool filled = false}) => TactilePressable(
          onTap: busy || onTap == null ? () {} : onTap,
          semanticLabel: label,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: filled ? accent : t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: filled ? null : Border.all(color: t.line)),
            child: Text(label, style: AppType.sans(size: 14, weight: FontWeight.w800, color: filled ? t.onAccent : t.ink)),
          ),
        );
    final showEdit = pending && !spoilage && onEdit != null;
    final showDecide = pending && canApprove && onDecide != null;
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text((record['inventoryName'] ?? 'Inventory item').toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink))),
          StatusChip(label: (record['status'] ?? 'approved').toString().toUpperCase(), tone: tone),
        ]),
        const SizedBox(height: AppTokens.s8),
        for (final l in recordLines(record, spoilage: spoilage)) Text(l, style: AppType.sans(size: 13, color: t.inkMuted)),
        if (showEdit || showDecide) ...[
          const SizedBox(height: AppTokens.s12),
          Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, alignment: WrapAlignment.end, children: [
            if (showEdit) btn('Edit', onEdit),
            if (showDecide) btn('Reject', () => onDecide!('rejected')),
            if (showDecide) btn('Approve', () => onDecide!('approved'), filled: true),
          ]),
        ],
      ]),
    );
  }
}

/// Item, quantity and notes for a pending resupply.
class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.request, required this.inventory});
  final Map<String, dynamic> request;
  final List<Map<String, dynamic>> inventory;
  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late String _id = (widget.request['inventoryId'] ?? '').toString();
  late final _qty = TextEditingController(text: '${widget.request['quantity'] ?? 1}');
  late final _notes = TextEditingController(text: (widget.request['notes'] ?? '').toString());
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _notes.dispose();
    super.dispose();
  }

  String get _name {
    for (final i in widget.inventory) {
      if ('${i['id']}' == _id) return (i['name'] ?? 'Unnamed').toString();
    }
    return 'Choose an item';
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      _PickerRow(label: 'Inventory item', value: _name, onTap: () async {
        final it = await pickInventoryItem(context, widget.inventory);
        if (it != null) setState(() => _id = '${it['id']}');
      }),
      const SizedBox(height: AppTokens.s12),
      ManageField(controller: _qty, accent: accent, label: 'Quantity', keyboardType: const TextInputType.numberWithOptions(decimal: true), mono: true),
      const SizedBox(height: AppTokens.s12),
      ManageField(controller: _notes, accent: accent, label: 'Notes'),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text(_error!, style: AppType.sans(size: 13, color: t.danger))),
      const SizedBox(height: AppTokens.s16),
      TactilePressable(
        onTap: () {
          final q = positiveQuantity(_qty.text);
          if (_id.isEmpty || q == null) return setState(() => _error = 'Select an item and enter a valid quantity');
          Navigator.of(context).pop((id: _id, qty: q, notes: _notes.text.trim()));
        },
        semanticLabel: 'Save changes',
        child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Save changes', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
      ),
    ]);
  }
}

class _SpoilSheet extends StatefulWidget {
  const _SpoilSheet({required this.inventory});
  final List<Map<String, dynamic>> inventory;
  @override
  State<_SpoilSheet> createState() => _SpoilSheetState();
}

class _SpoilSheetState extends State<_SpoilSheet> {
  String? _id, _name;
  String _reason = spoilageReasons.first;
  final _qty = TextEditingController(text: '1');
  final _notes = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      _PickerRow(label: 'Inventory item', value: _name ?? 'Choose an item', onTap: () async {
        final it = await pickInventoryItem(context, widget.inventory);
        if (it != null) {
          setState(() {
            _id = '${it['id']}';
            _name = (it['name'] ?? 'Unnamed').toString();
          });
        }
      }),
      const SizedBox(height: AppTokens.s12),
      ManageField(controller: _qty, accent: accent, label: 'Quantity affected', keyboardType: const TextInputType.numberWithOptions(decimal: true), mono: true),
      const SizedBox(height: AppTokens.s12),
      Text('Reason', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
      const SizedBox(height: AppTokens.s4),
      Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s4, children: [for (final r in spoilageReasons) ManageChip(label: r, on: r == _reason, accent: accent, onTap: () => setState(() => _reason = r))]),
      const SizedBox(height: AppTokens.s12),
      ManageField(controller: _notes, accent: accent, label: 'Details (optional)'),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text(_error!, style: AppType.sans(size: 13, color: t.danger))),
      const SizedBox(height: AppTokens.s16),
      TactilePressable(
        onTap: () {
          final q = positiveQuantity(_qty.text);
          if (_id == null || q == null) return setState(() => _error = 'Select an item and enter a valid quantity');
          Navigator.of(context).pop((id: _id!, qty: q, reason: _reason, notes: _notes.text.trim()));
        },
        semanticLabel: 'Submit for approval',
        child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Submit for approval', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
      ),
    ]);
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({required this.label, required this.value, required this.onTap});
  final String label, value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
        decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)),
        child: Row(children: [
          Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: AppType.sans(size: 11, color: t.inkMuted)),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
          ])),
          Icon(Icons.unfold_more_rounded, size: 18, color: t.inkFaint),
        ]),
      ),
    );
  }
}

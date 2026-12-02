import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/industry_specific/gas/utils/pump_config_cache.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../widgets/fuel_kit.dart';
import 'pump_config_math.dart';

/// Pump configuration on v2: one card per pump, an edit sheet with product
/// chips, and a confirm dialog for delete.
class FuelPumpConfigScreen extends StatelessWidget {
  const FuelPumpConfigScreen({super.key});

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
  List<Map<String, dynamic>> _pumps = const [];
  bool _loaded = false;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final cached = await PumpConfigCache.load(widget.businessId);
      if (mounted) setState(() {
        _pumps = cached;
        _loaded = cached.isNotEmpty;
      });
      if (!mounted) return;
      await context.read<RetailProvider>().initialize(widget.businessId);
      if (mounted) _fetch(quiet: true);
    });
  }

  Future<void> _fetch({bool quiet = false}) async {
    if (!quiet) setState(() => _refreshing = true);
    try {
      final retail = context.read<RetailProvider>();
      if (!quiet) await retail.loadProducts(forceRefresh: true);
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/pumps', query: {'isActive': 'true'});
      final rows = ((r['data'] as List?) ?? const []).cast<Map<String, dynamic>>();
      final fresh = PumpConfigCache.sort(rows.map(pumpRowToJson).toList());
      await PumpConfigCache.save(widget.businessId, fresh);
      if (!mounted) return;
      setState(() {
        _pumps = fresh;
        _loaded = true;
      });
      if (!quiet) notify(context, 'Pumps refreshed', badge: 'SYNCED', tone: IslandTone.info);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loaded = true);
      if (!quiet) notify(context, 'Failed to refresh pumps', subtitle: '$e', tone: IslandTone.warn);
    } finally {
      if (mounted && !quiet) setState(() => _refreshing = false);
    }
  }

  Future<void> _edit({Map<String, dynamic>? pump}) async {
    // Products must be loaded first. A pump saved with an empty product id
    // cannot resolve a price on its uploads.
    final retail = context.read<RetailProvider>();
    if (retail.products.where((p) => isDispensableCategory(p.category)).isEmpty) {
      await retail.loadProducts(forceRefresh: true);
    }
    if (!mounted) return;
    final products = retail.products.where((p) => isDispensableCategory(p.category)).toList();
    final input = await showManageSheet<_PumpInput>(
      context,
      title: pump == null ? 'Add pump' : 'Edit pump',
      builder: (_) => _PumpForm(pump: pump, products: products, accent: activeProfile(context).accent, suggestion: pump == null ? nextPumpNumber(_pumps) : null, others: _pumps),
    );
    if (input == null || !mounted) return;
    final product = products.where((p) => p.id == input.productId).firstOrNull;
    if (product == null) {
      notify(context, 'Selected product could not be found', subtitle: 'Please try again.', tone: IslandTone.warn);
      return;
    }
    try {
      final r = await ManagecareApiClient.instance.post(
        '/api/pumps/${widget.businessId}/pumps',
        body: pumpPayload(
          id: pump?['id']?.toString(),
          number: input.number,
          productId: product.id,
          productName: product.name,
          productUnit: product.unit,
          productPrice: product.price,
          model: input.model,
          serial: input.serial,
          manufacturer: input.manufacturer,
          year: input.year,
        ),
      );
      final saved = pumpRowToJson(Map<String, dynamic>.from(r as Map));
      await PumpConfigCache.upsert(widget.businessId, saved['id'].toString(), saved);
      if (!mounted) return;
      setState(() => _pumps = PumpConfigCache.sort([..._pumps.where((p) => p['id'] != saved['id']), saved]));
      notify(context, pump == null ? 'Pump added' : 'Pump updated', subtitle: 'Pump ${saved['pumpNumber'] ?? ''}', badge: 'SAVED');
    } catch (e) {
      if (mounted) notify(context, 'Failed to save pump', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _delete(Map<String, dynamic> pump) async {
    final id = pump['id']?.toString();
    if (id == null || id.isEmpty) return;
    final ok = await showManageDialog<bool>(
      context,
      title: 'Delete pump ${pump['pumpNumber'] ?? ''}?',
      message: 'It will no longer appear for pump sales or uploads.',
      actions: const [DialogAction('Cancel', false), DialogAction('Delete', true, destructive: true)],
    );
    if (ok != true || !mounted) return;
    try {
      await ManagecareApiClient.instance.put('/api/pumps/${widget.businessId}/pumps/$id', body: {'is_active': false});
      await PumpConfigCache.remove(widget.businessId, id);
      if (!mounted) return;
      setState(() => _pumps = PumpConfigCache.sort(_pumps.where((p) => p['id'] != id).toList()));
      notify(context, 'Pump deleted', badge: 'DONE', tone: IslandTone.info);
    } catch (e) {
      if (mounted) notify(context, 'Failed to delete pump', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(
                title: 'Pump configuration',
                subtitle: _loaded ? '${_pumps.length} ${_pumps.length == 1 ? 'pump' : 'pumps'}' : null,
                trailing: [
                  _refreshing
                      ? const SizedBox(width: 48, height: 48, child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
                      : ManageIconButton(tooltip: 'Refresh pumps', icon: Icon(Icons.refresh, color: t.ink), onPressed: _fetch),
                ],
              ),
              Expanded(
                child: !_loaded
                    ? const FuelListSkeleton(rows: 4)
                    : RefreshIndicator(
                        onRefresh: _fetch,
                        color: profile.accent,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                          itemCount: _pumps.length + 1,
                          itemBuilder: (context, i) {
                            if (i == 0) {
                              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                TactilePressable(
                                  onTap: () => _edit(),
                                  semanticLabel: 'Add pump',
                                  child: Container(
                                    height: 52,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(color: profile.accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      Icon(Icons.add_rounded, color: t.onAccent),
                                      const SizedBox(width: AppTokens.s8),
                                      Text('Add pump', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                                    ]),
                                  ),
                                ),
                                const SizedBox(height: AppTokens.s12),
                                if (_pumps.isEmpty) const Padding(padding: EdgeInsets.only(top: AppTokens.s24), child: FuelMessage(title: 'No pumps configured yet', body: 'Add a pump to start recording pump sales and uploads.')),
                              ]);
                            }
                            final p = _pumps[i - 1];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: AppTokens.s8),
                              child: StaggerIn(
                                index: i < 8 ? i : 0,
                                child: ManageCard(
                                  onTap: () => _edit(pump: p),
                                  semanticLabel: 'Pump ${p['pumpNumber'] ?? ''}, ${pumpSubtitle(p)}. Tap to edit.',
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s4, AppTokens.s12),
                                  child: Row(children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(color: AppTokens.tint(profile.accent), shape: BoxShape.circle),
                                      child: Icon(Icons.local_gas_station_rounded, color: profile.accent),
                                    ),
                                    const SizedBox(width: AppTokens.s12),
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text('Pump ${p['pumpNumber'] ?? ''}', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                                        Text(pumpSubtitle(p), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
                                      ]),
                                    ),
                                    ManageIconButton(
                                      tooltip: 'Pump options',
                                      icon: Icon(Icons.more_vert_rounded, color: t.inkMuted),
                                      onPressed: () => showActionSheet(context, title: 'Pump ${p['pumpNumber'] ?? ''}', items: [
                                        ActionSheetItem(icon: Icons.edit_outlined, label: 'Edit pump', onTap: () => _edit(pump: p)),
                                        ActionSheetItem(icon: Icons.delete_outline, label: 'Delete pump', onTap: () => _delete(p)),
                                      ]),
                                    ),
                                  ]),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PumpInput {
  const _PumpInput({required this.number, required this.productId, required this.model, required this.serial, required this.manufacturer, required this.year});
  final String number, model, serial, manufacturer, year;
  final String productId;
}

class _PumpForm extends StatefulWidget {
  const _PumpForm({required this.pump, required this.products, required this.accent, required this.suggestion, required this.others});
  final Map<String, dynamic>? pump;
  final List<Product> products;
  final Color accent;
  final String? suggestion;
  final List<Map<String, dynamic>> others;
  @override
  State<_PumpForm> createState() => _PumpFormState();
}

class _PumpFormState extends State<_PumpForm> {
  late final _number = TextEditingController(text: widget.pump?['pumpNumber']?.toString() ?? widget.suggestion ?? '');
  late final _model = TextEditingController(text: widget.pump?['model']?.toString() ?? '');
  late final _serial = TextEditingController(text: widget.pump?['serialNumber']?.toString() ?? '');
  late final _maker = TextEditingController(text: widget.pump?['manufacturer']?.toString() ?? '');
  late final _year = TextEditingController(text: widget.pump?['manufactureYear']?.toString() ?? '');
  late String? _product = widget.pump?['productId']?.toString() ?? (widget.products.isNotEmpty ? widget.products.first.id : null);

  @override
  void dispose() {
    for (final c in [_number, _model, _serial, _maker, _year]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final blocker = pumpBlocker(number: _number.text, productId: _product);
    if (blocker != null) {
      notify(context, blocker, tone: IslandTone.warn);
      return;
    }
    if (pumpNumberTaken(_number.text, widget.others, exceptId: widget.pump?['id']?.toString())) {
      notify(context, 'Pump ${_number.text.trim()} already exists', subtitle: 'Use a different number.', tone: IslandTone.warn);
      return;
    }
    Navigator.pop(context, _PumpInput(number: _number.text, productId: _product!, model: _model.text, serial: _serial.text, manufacturer: _maker.text, year: _year.text));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final a = widget.accent;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ManageField(controller: _number, label: 'Pump number', mono: true, accent: a, autofocus: widget.pump == null),
        const SizedBox(height: AppTokens.s16),
        Text('Dispensing product', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
        const SizedBox(height: AppTokens.s8),
        if (widget.products.isEmpty)
          Text('No fuel products yet. Add one under Fuel stock first.', style: AppType.sans(size: 13, color: t.inkMuted))
        else
          Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
            for (final p in widget.products) ManageChip(label: '${p.name} (${p.unit})', on: _product == p.id, accent: a, onTap: () => setState(() => _product = p.id)),
          ]),
        const SizedBox(height: AppTokens.s16),
        Row(children: [
          Expanded(child: ManageField(controller: _model, label: 'Pump model', accent: a)),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: ManageField(controller: _maker, label: 'Manufacturer', accent: a)),
        ]),
        const SizedBox(height: AppTokens.s8),
        Row(children: [
          Expanded(child: ManageField(controller: _serial, label: 'Serial number', mono: true, accent: a)),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: ManageField(controller: _year, label: 'Year made', mono: true, accent: a, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], onSubmitted: (_) => _save())),
        ]),
        const SizedBox(height: AppTokens.s16),
        TactilePressable(
          onTap: _save,
          semanticLabel: 'Save pump',
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: a, borderRadius: BorderRadius.circular(AppTokens.rControl)),
            child: Text('Save pump', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
          ),
        ),
      ]),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/naira_input_formatter.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/industry_specific/gas/screens/petroleum_badge_context.dart';
import '../../../presentation/industry_specific/gas/utils/pump_config_cache.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../presentation/shared/payment_method_sheet.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/connectivity_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../widgets/fuel_kit.dart';
import 'pump_sale_flow.dart';
import 'pump_sale_math.dart';

/// Pump sale on v2. Same backend calls and post-sale steps as the old
/// `GasPumpScreen`; the layout, controls and feedback are new.
class FuelPumpScreen extends StatelessWidget {
  const FuelPumpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.watch<BusinessProvider>().currentBusiness?.id;
    if (id == null)
      return const Scaffold(body: FuelMessage(title: 'No business selected'));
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
  static const _poll = Duration(seconds: 15);

  final _amount = TextEditingController();
  final _volume = TextEditingController();
  bool _byAmount = true;
  bool _processing = false;
  bool _syncing = false;

  String? _productId;
  String? _pumpId;
  String? _pumpNumber;
  String? _pumpName;

  List<Map<String, dynamic>> _pumps = const [];
  bool _pumpsLoaded = false;
  final Set<String> _assigned = {};
  bool _assignmentLoaded = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAssigned();
      _loadPumps();
      _syncPending();
      _timer = Timer.periodic(_poll, (_) => _fetchPumps());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _amount.dispose();
    _volume.dispose();
    super.dispose();
  }

  bool get _isOperator =>
      (context.read<AuthProvider>().currentUser?.role.toLowerCase() ?? '') ==
      'pump_operator';

  Future<void> _syncPending() async {
    if (_syncing) return;
    _syncing = true;
    try {
      final n = await context.read<RetailProvider>().syncPendingPumpSales();
      if (mounted && n > 0)
        notify(context, '$n pending pump ${n == 1 ? 'sale' : 'sales'} synced',
            badge: 'SYNCED');
    } catch (e) {
      debugPrint('[FuelPump] Pending sync skipped: $e');
    } finally {
      _syncing = false;
    }
  }

  /// Shows the cached pump list at once, then refreshes it from the server.
  Future<void> _loadPumps() async {
    final cached = await PumpConfigCache.load(widget.businessId);
    if (!mounted) return;
    setState(() {
      if (_pumps.isEmpty) _pumps = cached;
      _pumpsLoaded = true;
    });
    _fetchPumps();
  }

  Future<void> _fetchPumps() async {
    if (!mounted) return;
    try {
      final r = await ManagecareApiClient.instance.get(
          '/api/pumps/${widget.businessId}/pumps',
          query: {'isActive': 'true'});
      final rows =
          ((r['data'] as List?) ?? const []).cast<Map<String, dynamic>>();
      final fresh = PumpConfigCache.sort(rows.map(pumpRowToJson).toList());
      if (fresh.isEmpty || PumpConfigCache.same(fresh, _pumps)) return;
      await PumpConfigCache.save(widget.businessId, fresh);
      if (mounted) setState(() => _pumps = fresh);
    } catch (_) {
      // A missed poll keeps the cached list on screen.
    }
  }

  Future<void> _loadAssigned() async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null || user.id.isEmpty) {
      if (mounted) setState(() => _assignmentLoaded = true);
      return;
    }
    try {
      final r = await ManagecareApiClient.instance
          .get('/api/workers/${widget.businessId}/${user.id}');
      final perms = r == null
          ? const <String, dynamic>{}
          : Map<String, dynamic>.from(r['permissions'] as Map? ?? {});
      final ids = ((perms['assignedPumpIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty);
      if (!mounted) return;
      setState(() {
        _assigned
          ..clear()
          ..addAll(ids);
        _assignmentLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _assignmentLoaded = true);
    }
  }

  List<Map<String, dynamic>> get _visiblePumps =>
      _isOperator && _assigned.isNotEmpty
          ? _pumps.where((p) => _assigned.contains(p['id'])).toList()
          : _pumps;

  void _choosePump(Map<String, dynamic> p) {
    HapticFeedback.selectionClick();
    setState(() {
      _pumpId = p['id']?.toString();
      _pumpNumber = p['pumpNumber']?.toString();
      _pumpName = 'Pump ${p['pumpNumber'] ?? ''}';
      _productId = p['productId']?.toString();
    });
  }

  double get _entered =>
      (_byAmount
          ? parseNaira(_amount.text)
          : double.tryParse(_volume.text.replaceAll(',', '').trim())) ??
      0;

  Future<void> _confirm(dynamic product) async {
    final retail = context.read<RetailProvider>();
    final auth = context.read<AuthProvider>();
    final business = context.read<BusinessProvider>().currentBusiness;
    if (business == null) return;
    final quote = quotePumpSale(
        price: product.price,
        unit: product.unit,
        byAmount: _byAmount,
        entered: _entered);
    final blocker = pumpSaleBlocker(
        quote: quote, isPumpOperator: _isOperator, pumpId: _pumpId);
    if (blocker != null) {
      notify(context, blocker, tone: IslandTone.warn);
      return;
    }
    final method = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PaymentMethodSheet(amount: quote.amount),
    );
    if (method == null || !mounted) return;

    setState(() => _processing = true);
    final workerId = auth.currentUser?.id;
    final workerName =
        auth.currentUser?.fullName ?? auth.currentUser?.email ?? 'Pump';
    try {
      final res = await retail.fuelSale(
        productId: product.id,
        amountPaid: _byAmount ? _entered : null,
        quantity: _byAmount ? null : _entered,
        paymentMethod: method,
        workerId: workerId,
        workerName: workerName,
        storeId: business.id,
        pumpId: _pumpId,
        pumpNumber: _pumpNumber,
        pumpName: _pumpName,
        badgeId: retail.selectedPetroleumBadgeId,
        badgeNumber: retail.selectedPetroleumBadgeNumber,
      );
      if (!mounted) return;
      final offline = res['offlineQueued'] == true;
      notify(
        context,
        offline ? 'Saved offline, will sync' : 'Sale recorded',
        subtitle: '${res['quantity']} ${product.unit} · ${res['total']}',
        badge: offline ? 'QUEUED' : 'SAVED',
        tone: offline ? IslandTone.warn : IslandTone.ok,
      );
      setState(() => _processing = false);

      final label = paymentLabel(method);
      final sale = buildFuelSaleMap(
        res: res,
        productName: product.name,
        unit: product.unit,
        unitPrice: product.price,
        quotedQty: quote.quantity,
        quotedAmount: quote.amount,
        paymentMethod: label,
        workerName: workerName,
        workerId: workerId,
        businessName: business.name,
        businessAddress: business.address,
        pumpId: _pumpId,
        pumpNumber: _pumpNumber,
        pumpName: _pumpName,
      );
      try {
        if (await sendFuelSaleEmails(context, sale, label) && mounted)
          notify(context, 'Receipt emailed',
              badge: 'EMAIL', tone: IslandTone.info);
      } catch (e) {
        debugPrint('[FuelPump] Email failed: $e');
        if (mounted)
          notify(context, 'Sale saved, email failed', tone: IslandTone.warn);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      await sendFuelOrderAlert(context, res);
      if (!mounted) return;
      await showFuelReceipt(context, sale);
      if (!mounted) return;
      _amount.clear();
      _volume.clear();
      setState(() {
        _productId = null;
        _pumpId = null;
        _pumpNumber = null;
        _pumpName = null;
      });
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    } catch (e) {
      if (mounted)
        notify(context, 'Sale failed', subtitle: '$e', tone: IslandTone.warn);
    } finally {
      if (mounted && _processing) setState(() => _processing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final retail = context.watch<RetailProvider>();
    final online =
        context.select<ConnectivityProvider, bool>((c) => c.isConnected);
    if (online)
      WidgetsBinding.instance
          .addPostFrameCallback((_) => mounted ? _syncPending() : null);

    final products =
        retail.products.where((p) => isPumpCategory(p.category)).toList();
    final pumps = _visiblePumps;
    if (_pumpId == null && pumps.isNotEmpty) {
      // Same as the old screen: the first pump is chosen until the cashier picks another.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pumpId == null) _choosePump(pumps.first);
      });
    }
    final operatorBlocked = _isOperator && _assignmentLoaded && pumps.isEmpty;
    final selected = products.where((p) => p.id == _productId).firstOrNull ??
        (products.isNotEmpty ? products.first : null);
    final quote = selected == null
        ? const PumpQuote(quantity: 0, amount: 0)
        : quotePumpSale(
            price: selected.price,
            unit: selected.unit,
            byAmount: _byAmount,
            entered: _entered);
    final businessName =
        context.read<BusinessProvider>().currentBusiness?.name ?? '';

    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(title: 'Pump sale', subtitle: businessName),
              Expanded(
                child: products.isEmpty
                    ? const FuelMessage(
                        title: 'No fuel products yet',
                        body:
                            'Add a product with the category Fuel, Petrol, Diesel, Kerosene or Gas.')
                    : ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(AppTokens.s16,
                            AppTokens.s12, AppTokens.s16, AppTokens.s16),
                        children: [
                          const _BadgeRow(),
                          if (operatorBlocked)
                            ManageCard(
                                child: Text(
                                    'No pump is assigned to this account. Ask the owner or manager to assign a pump before recording sales.',
                                    style:
                                        AppType.sans(size: 13, color: t.ink)))
                          else if (!_pumpsLoaded ||
                              (_isOperator && !_assignmentLoaded))
                            const SkeletonBlock(
                                height: 48, radius: AppTokens.rControl)
                          else if (pumps.isNotEmpty) ...[
                            _Label('Pump'),
                            const SizedBox(height: AppTokens.s8),
                            Wrap(
                                spacing: AppTokens.s8,
                                runSpacing: AppTokens.s8,
                                children: [
                                  for (final p in pumps)
                                    ManageChip(
                                      label:
                                          'Pump ${p['pumpNumber'] ?? ''} · ${p['productName'] ?? 'Fuel'}',
                                      on: _pumpId == p['id']?.toString(),
                                      accent: profile.accent,
                                      onTap: () => _choosePump(p),
                                    ),
                                ]),
                          ] else ...[
                            _Label('Fuel product'),
                            const SizedBox(height: AppTokens.s8),
                            Wrap(
                                spacing: AppTokens.s8,
                                runSpacing: AppTokens.s8,
                                children: [
                                  for (final p in products)
                                    ManageChip(
                                      label:
                                          '${p.name} · ${formatNairaPrecise(p.price)}/${p.unit}',
                                      on: selected?.id == p.id,
                                      accent: profile.accent,
                                      onTap: () =>
                                          setState(() => _productId = p.id),
                                    ),
                                ]),
                          ],
                          if (selected != null) ...[
                            const SizedBox(height: AppTokens.s12),
                            Text(
                                '${selected.name} at ${formatNairaPrecise(selected.price)} per ${selected.unit}',
                                style:
                                    AppType.sans(size: 12, color: t.inkMuted)),
                          ],
                          const SizedBox(height: AppTokens.s16),
                          Row(children: [
                            Expanded(
                                child: _Mode(
                                    label: 'By amount',
                                    on: _byAmount,
                                    accent: profile.accent,
                                    onTap: () =>
                                        setState(() => _byAmount = true))),
                            const SizedBox(width: AppTokens.s8),
                            Expanded(
                                child: _Mode(
                                    label: 'By volume',
                                    on: !_byAmount,
                                    accent: profile.accent,
                                    onTap: () =>
                                        setState(() => _byAmount = false))),
                          ]),
                          const SizedBox(height: AppTokens.s16),
                          if (_byAmount)
                            ManageField(
                              key: const ValueKey('amount'),
                              controller: _amount,
                              label: 'Amount to pay',
                              prefixText: '₦',
                              mono: true,
                              accent: profile.accent,
                              autofocus: true,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters: const [NairaInputFormatter()],
                              onChanged: (_) => setState(() {}),
                            )
                          else
                            ManageField(
                              key: const ValueKey('volume'),
                              controller: _volume,
                              label: 'Volume to dispense',
                              suffixText: selected?.unit ?? 'units',
                              mono: true,
                              accent: profile.accent,
                              autofocus: true,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.]'))
                              ],
                              onChanged: (_) => setState(() {}),
                            ),
                          const SizedBox(height: AppTokens.s16),
                          ManageCard(
                            padding: const EdgeInsets.all(AppTokens.s16),
                            child: Row(children: [
                              Expanded(
                                child: Text(_byAmount ? 'Volume' : 'Total cost',
                                    style: AppType.sans(
                                        size: 14,
                                        weight: FontWeight.w600,
                                        color: t.inkMuted)),
                              ),
                              if (_byAmount)
                                Text(
                                    pumpQuantityText(
                                        quote.quantity, selected?.unit ?? ''),
                                    style: AppType.mono(
                                        size: 24,
                                        weight: FontWeight.w800,
                                        color: t.ink))
                              else
                                OdometerText(
                                    value: quote.amount,
                                    format: formatNairaPrecise,
                                    style: AppType.mono(
                                        size: 24,
                                        weight: FontWeight.w800,
                                        color: t.ink)),
                            ]),
                          ),
                          if (_byAmount &&
                              quote.isValid &&
                              (quote.amount - _entered).abs() > 0.005) ...[
                            const SizedBox(height: AppTokens.s8),
                            Text(
                                'Whole units only. You will be charged ${formatNairaPrecise(quote.amount)}.',
                                style:
                                    AppType.sans(size: 12, color: t.inkMuted)),
                          ],
                        ],
                      ),
              ),
              if (selected != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16,
                      AppTokens.s8, AppTokens.s16, AppTokens.s16),
                  child: TactilePressable(
                    onTap: _processing || operatorBlocked
                        ? null
                        : () => _confirm(selected),
                    semanticLabel: 'Confirm sale',
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 160),
                      opacity: quote.isValid && !operatorBlocked ? 1 : 0.55,
                      child: Container(
                        height: 56,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: profile.accent,
                            borderRadius:
                                BorderRadius.circular(AppTokens.rControl)),
                        child: _processing
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2.4, color: t.onAccent))
                            : Text(
                                quote.isValid
                                    ? 'Confirm sale · ${formatNairaPrecise(quote.amount)}'
                                    : 'Confirm sale',
                                style: AppType.sans(
                                    size: 16,
                                    weight: FontWeight.w800,
                                    color: t.onAccent)),
                      ),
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

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(text,
            style: AppType.sans(
                size: 13,
                weight: FontWeight.w800,
                color: AppTokens.of(context).ink)),
      );
}

class _Mode extends StatelessWidget {
  const _Mode(
      {required this.label,
      required this.on,
      required this.accent,
      required this.onTap});
  final String label;
  final bool on;
  final Color accent;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? AppTokens.tint(accent) : t.surface,
          borderRadius: BorderRadius.circular(AppTokens.rControl),
          border: Border.all(color: on ? accent : t.line),
        ),
        child: Text(label,
            style: AppType.sans(
                size: 14,
                weight: FontWeight.w700,
                color: on ? AppTokens.deepen(accent) : t.inkMuted)),
      ),
    );
  }
}

/// Stock badge picker, shown for petroleum stations only.
class _BadgeRow extends StatefulWidget {
  const _BadgeRow();
  @override
  State<_BadgeRow> createState() => _BadgeRowState();
}

class _BadgeRowState extends State<_BadgeRow> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = context.read<BusinessProvider>().currentBusiness?.id;
      if (id == null || id.isEmpty) return;
      final retail = context.read<RetailProvider>();
      retail.initialize(id);
      retail.loadPetroleumBadges();
    });
  }

  String _id(Map<String, dynamic> b) =>
      '${b['id'] ?? b['badge_id'] ?? b['badgeId'] ?? ''}';
  String _number(Map<String, dynamic> b) =>
      '${b['badge_number'] ?? b['badgeNumber'] ?? b['badge_code'] ?? b['badgeCode'] ?? b['number'] ?? b['name'] ?? _id(b)}';

  @override
  Widget build(BuildContext context) {
    final type = context.select<BusinessProvider, String>(
        (p) => p.currentBusiness?.businessType.toLowerCase() ?? '');
    if (!(type.contains('petroleum') || type.contains('petrol')))
      return const SizedBox.shrink();
    final t = AppTokens.of(context);
    final retail = context.watch<RetailProvider>();
    final number = retail.selectedPetroleumBadgeNumber;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s16),
      child: ManageCard(
        padding: const EdgeInsets.fromLTRB(
            AppTokens.s16, AppTokens.s4, AppTokens.s4, AppTokens.s4),
        onTap: () => showActionSheet(context, title: 'Stock badge', items: [
          ActionSheetItem(
              icon: Icons.all_inclusive_rounded,
              label: 'All badges',
              onTap: () => retail.selectPetroleumBadge(null)),
          for (final b in retail.petroleumBadges)
            ActionSheetItem(
                icon: Icons.badge_outlined,
                label: 'Badge ${_number(b)}',
                onTap: () => retail.selectPetroleumBadge(_id(b))),
        ]),
        semanticLabel:
            'Stock badge, ${number == null ? 'all badges' : 'badge $number'}',
        child: Row(children: [
          Icon(Icons.badge_outlined, size: 20, color: t.inkMuted),
          const SizedBox(width: AppTokens.s12),
          Expanded(
              child: Text(number == null ? 'All badges' : 'Badge $number',
                  style: AppType.sans(
                      size: 14, weight: FontWeight.w700, color: t.ink))),
          if (retail.isLoadingPetroleumBadges)
            const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2)),
          ManageIconButton(
            tooltip: 'Badge accountability',
            icon: Icon(Icons.fact_check_outlined, color: t.inkMuted),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const PetroleumBadgeAccountabilityScreen())),
          ),
        ]),
      ),
    );
  }
}

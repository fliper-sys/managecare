import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../business_profiles/business_profiles.dart';
import '../../core/constants/routes.dart' show Routes;
import '../../core/utils/whatsapp_utils.dart';
import '../../design/ambient_background.dart';
import '../../presentation/industry_specific/gas/utils/fuel_station_scope.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import '../../providers/retail_provider.dart';
import '../../services/managecare_api_client.dart';
import '../../shared_features/session/tenant_scope.dart';
import 'fuel_home_data.dart';
import 'fuel_home_view.dart';
import 'fuel_ops.dart';

/// Fuel station home on v2, for petroleum stations and gas plants. The only
/// fuel v2 file that reads providers. Reached through `UiV2Switch` in the
/// router, so a business that is not on v2 keeps the old dashboard.
class FuelHomeScreen extends StatelessWidget {
  const FuelHomeScreen({super.key, required this.mode});
  final FuelStationMode mode;

  @override
  Widget build(BuildContext context) {
    final b = context.select<BusinessProvider, (String?, String?)>((p) => (p.currentBusiness?.id, p.currentBusiness?.businessType));
    if (b.$1 == null) return const SizedBox.shrink();
    if (!FuelStationScope.matches(mode, b.$2)) {
      return FuelStationScope.mismatchScaffold(mode: mode, businessType: b.$2);
    }
    return TenantScope(tenantId: b.$1!, child: _FuelBody(mode: mode));
  }
}

class _FuelBody extends StatefulWidget {
  const _FuelBody({required this.mode});
  final FuelStationMode mode;
  @override
  State<_FuelBody> createState() => _FuelBodyState();
}

class _FuelBodyState extends State<_FuelBody> {
  bool _loading = true;
  double _amount = 0, _litres = 0, _stock = 0;
  int _tx = 0, _fuelProducts = 0, _pending = 0, _declined = 0;
  List<FuelSaleRow> _recent = const [];
  DateTime _day = DateTime.now();
  StreamSubscription<Map<String, dynamic>>? _metricsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _historySub;

  bool get _petroleum => widget.mode == FuelStationMode.petroleum;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _metricsSub?.cancel();
    _historySub?.cancel();
    super.dispose();
  }

  void _applyMetrics(Map<String, dynamic> m) {
    _amount = (m['totalAmount'] as num?)?.toDouble() ?? 0;
    _litres = (m['totalVolume'] as num?)?.toDouble() ?? 0;
    _tx = (m['transactions'] as num?)?.toInt() ?? 0;
  }

  Future<void> _counts(String? businessId, String? workerId) async {
    if (businessId == null || businessId.isEmpty) return;
    try {
      final r = await ManagecareApiClient.instance.get(
        '/api/pumps/$businessId/uploads/counts',
        query: {if (workerId != null && workerId.isNotEmpty) 'workerId': workerId},
      );
      if (!mounted || r is! Map) return;
      setState(() {
        _pending = (r['pending_review_count'] as num?)?.toInt() ?? 0;
        _declined = (r['declined_count'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      // The counts are decoration; the fuel figures still load without them.
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final retail = context.read<RetailProvider>();
    final businessId = context.read<BusinessProvider>().currentBusiness?.id;
    final user = context.read<AuthProvider>().currentUser;
    if (retail.products.isEmpty) await retail.loadProducts();
    final start = DateTime(_day.year, _day.month, _day.day);
    final end = DateTime(_day.year, _day.month, _day.day, 23, 59, 59);
    final isOp = _petroleum && user?.role != null && FuelAccess.from(petroleum: true, isOwner: false, role: user!.role, permissions: const []).isPumpOperator;
    try {
      final results = await Future.wait<dynamic>([
        retail.getFuelMetrics(start: start, end: end),
        retail.getFuelSalesHistory(start: start, end: end, limit: 5),
        _counts(businessId, isOp ? user?.id : null),
      ]);
      final fuel = retail.products.where((p) {
        final c = p.category.toLowerCase();
        return c.contains('fuel') || c.contains('petroleum') || c.contains('petrol') || c.contains('diesel') || c.contains('kerosene') || c.contains('gas');
      }).toList();
      if (!mounted) return;
      setState(() {
        _applyMetrics(results[0] as Map<String, dynamic>);
        _recent = [for (final m in results[1] as List<Map<String, dynamic>>) fuelSaleRowFrom(m)];
        _stock = fuel.fold(0.0, (s, p) => s + p.stock);
        _fuelProducts = fuel.length;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
    _metricsSub?.cancel();
    _historySub?.cancel();
    _metricsSub = retail.watchFuelMetrics(start: start, end: end).listen((m) {
      if (mounted) setState(() => _applyMetrics(m));
    });
    _historySub = retail.watchFuelSalesHistory(start: start, end: end, limit: 5).listen((h) {
      if (mounted) setState(() => _recent = [for (final m in h) fuelSaleRowFrom(m)]);
    });
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (picked == null || !mounted) return;
    setState(() => _day = picked);
    _load();
  }

  void _open(FuelOp op) {
    if (op.id == FuelOpId.support) {
      WhatsAppUtils.openCustomerSupport(context);
      return;
    }
    final route = op.route;
    if (route != null) Navigator.of(context).pushNamed(route).then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final bp = context.watch<BusinessProvider>();
    final user = auth.currentUser;
    final access = FuelAccess.from(
      petroleum: _petroleum,
      isOwner: user?.isOwner == true,
      role: user?.role ?? '',
      permissions: user?.permissions ?? const [],
    );
    final profile = BusinessProfiles.forType(widget.mode.storageValue)!;
    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelHomeView(
            profile: profile,
            data: FuelHomeData(
              businessName: bp.currentBusiness?.name ?? '',
              day: _day,
              amount: _amount,
              litres: _litres,
              transactions: _tx,
              stockLitres: _stock,
              fuelProducts: _fuelProducts,
              pendingReview: access.hasFull && _petroleum ? _pending : 0,
              declined: access.isPumpOperator || (access.hasFull && _petroleum) ? _declined : 0,
              recent: _recent,
              loading: _loading,
            ),
            ops: fuelOperations(access, pendingReview: _pending, declined: _declined),
            onOp: _open,
            onPickDay: _pickDay,
            onViewAll: () => Navigator.of(context).pushNamed(_petroleum ? Routes.petroleumSalesHistory : Routes.gasSalesHistory),
            onRefresh: _load,
            onNotifications: () => Navigator.of(context).pushNamed(Routes.notifications),
          ),
        ),
      ),
    );
  }
}

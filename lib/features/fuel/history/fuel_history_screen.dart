import 'dart:async';
import 'dart:core';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart' show Routes;
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../presentation/industry_specific/gas/screens/petroleum_badge_context.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../services/receipt_manager.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../widgets/fuel_kit.dart';
import 'fuel_history_data.dart';

/// Fuel sales history on v2 (pump sales, mini mart sales, daily uploads).
/// Same data calls as the old `GasSalesHistoryScreen`.
class FuelHistoryScreen extends StatelessWidget {
  const FuelHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.watch<BusinessProvider>().currentBusiness?.id;
    if (id == null) return const SizedBox.shrink();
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

  int _tab = 0;
  bool _loading = true;
  List<Map<String, dynamic>> _sales = const [];
  List<PumpSaleLine> _pump = const [];
  double _amount = 0, _litres = 0;
  int _tx = 0;
  DateTimeRange? _range;
  List<MartSaleLine> _mart = const [];
  List<UploadLine> _uploads = const [];
  bool _martLoading = true, _uploadsLoading = true;
  Timer? _timer;
  StreamSubscription<Map<String, dynamic>>? _metricsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _historySub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _pollSecondary();
      _timer = Timer.periodic(_poll, (_) => _pollSecondary());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _metricsSub?.cancel();
    _historySub?.cancel();
    super.dispose();
  }

  DateTime? get _start => _range == null
      ? null
      : DateTime(_range!.start.year, _range!.start.month, _range!.start.day);
  DateTime? get _end => _range == null
      ? null
      : DateTime(
          _range!.end.year, _range!.end.month, _range!.end.day, 23, 59, 59);

  void _apply(Map<String, dynamic> m) {
    _amount = fuelNum(m['totalAmount']);
    _litres = fuelNum(m['totalVolume']);
    _tx = (m['transactions'] as num?)?.toInt() ?? 0;
  }

  /// Rows are parsed once when data arrives, not on every rebuild.
  void _setSales(List<Map<String, dynamic>> raw) {
    final badges = context.read<RetailProvider>().petroleumBadges;
    _sales = raw;
    _pump = [
      for (final m in raw)
        pumpSaleLine(m, (r) => petroleumBadgeAllocationSummary(badges, r))
    ];
  }

  Future<void> _load({int limit = 100}) async {
    if (!mounted) return;
    setState(() => _loading = true);
    final retail = context.read<RetailProvider>();
    try {
      final r = await Future.wait<dynamic>([
        retail.getFuelMetrics(start: _start, end: _end),
        retail.getFuelSalesHistory(start: _start, end: _end, limit: limit),
      ]);
      if (!mounted) return;
      setState(() {
        _apply(r[0] as Map<String, dynamic>);
        _setSales(r[1] as List<Map<String, dynamic>>);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
    _metricsSub?.cancel();
    _historySub?.cancel();
    _metricsSub = retail.watchFuelMetrics(start: _start, end: _end).listen((m) {
      if (mounted) setState(() => _apply(m));
    });
    _historySub = retail
        .watchFuelSalesHistory(start: _start, end: _end, limit: limit)
        .listen((h) {
      if (mounted) setState(() => _setSales(h));
    });
  }

  /// Mini mart sales and daily uploads refresh on a timer, as before.
  Future<void> _pollSecondary() async {
    if (!mounted || _tab == 0) return;
    final retail = context.read<RetailProvider>();
    if (_tab == 1) {
      try {
        final sales = await retail.getSalesHistory(limit: 150);
        if (mounted) {
          setState(() {
            _mart = [
              for (final s in sales)
                if (!isFuelSaleMap(s)) martSaleLine(s)
            ];
            _martLoading = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() => _martLoading = false);
      }
      return;
    }
    try {
      final r = await ManagecareApiClient.instance.get(
          '/api/pumps/${widget.businessId}/uploads',
          query: {'limit': '100', 'summary': 'true'});
      final rows =
          ((r['data'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (mounted) {
        setState(() {
          _uploads = [
            for (final row in rows) uploadLine(pumpUploadRowToJson(row))
          ];
          _uploadsLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _uploadsLoading = false);
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: now,
        initialDateRange: _range);
    if (picked == null || !mounted) return;
    setState(() => _range = picked);
    _load();
  }

  void _clearRange() {
    setState(() => _range = null);
    _load(limit: 500);
  }

  void _open(String id) {
    if (id.isEmpty) return;
    Navigator.of(context).pushNamed(Routes.salesReceipt, arguments: id);
  }

  Future<void> _reprint(String id) async {
    if (id.isEmpty) return;
    final sale = await context.read<RetailProvider>().getSaleById(id);
    if (!mounted) return;
    if (sale == null) {
      notify(context, 'Could not load this receipt yet', badge: 'RECEIPT');
      return;
    }
    await ReceiptManager.handlePostSale(context, sale,
        invoiceGeneratedBeforeCheckout: true);
  }

  Future<void> _actions(String id) async {
    await showActionSheet(context, title: 'Receipt', items: [
      ActionSheetItem(
          icon: Icons.receipt_long_outlined,
          label: 'View receipt',
          onTap: () => _open(id)),
      ActionSheetItem(
          icon: Icons.print_outlined,
          label: 'Reprint receipt',
          onTap: () => _reprint(id)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final range = _range;
    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
              child: Column(children: [
            const FuelHeader(title: 'Fuel sales history'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
              child: Row(children: [
                Expanded(
                    child: FuelStat(
                        label: 'Revenue',
                        value: formatNairaPrecise(_amount),
                        loading: _loading)),
                const SizedBox(width: AppTokens.s8),
                Expanded(
                    child: FuelStat(
                        label: 'Volume',
                        value: fuelLitres(_litres),
                        loading: _loading)),
                const SizedBox(width: AppTokens.s8),
                Expanded(
                    child: FuelStat(
                        label: 'Sales', value: '$_tx', loading: _loading)),
              ]),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                children: [
                  ManageChip(
                    label: range == null
                        ? 'Dates'
                        : '${fuelDay(range.start)} - ${fuelDay(range.end)}',
                    on: range != null,
                    accent: profile.accent,
                    icon: Icons.date_range_outlined,
                    onTap: _pickRange,
                  ),
                  if (range != null)
                    ManageChip(
                        label: 'Clear',
                        on: false,
                        accent: profile.accent,
                        icon: Icons.close_rounded,
                        onTap: _clearRange),
                  ManageChip(
                      label: 'Load all',
                      on: false,
                      accent: profile.accent,
                      icon: Icons.all_inclusive_rounded,
                      onTap: () {
                        setState(() => _range = null);
                        _load(limit: 500);
                      }),
                ],
              ),
            ),
            FuelSegments(
                labels: const ['Pump sales', 'Mini mart', 'Daily uploads'],
                index: _tab,
                onChanged: (i) {
                  setState(() => _tab = i);
                  _pollSecondary();
                },
                accent: profile.accent),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(
                  key: ValueKey(_tab),
                  child: switch (_tab) {
                    0 => _pumpList(t),
                    1 => _martList(t),
                    _ => _uploadList(t),
                  },
                ),
              ),
            ),
          ])),
        ),
      ),
    );
  }

  Widget _pumpList(AppTokens t) {
    if (_loading && _pump.isEmpty) return const FuelListSkeleton();
    if (_pump.isEmpty)
      return FuelMessage(
          title: 'No fuel sales yet',
          body: _range == null
              ? 'Pump sales will show here as they are recorded.'
              : 'Nothing in this date range.');
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
            AppTokens.s16, AppTokens.s4, AppTokens.s16, AppTokens.s32),
        itemCount: _pump.length,
        separatorBuilder: (_, __) => const SizedBox(height: AppTokens.s8),
        itemBuilder: (context, i) {
          final s = _pump[i];
          return StaggerIn(
            index: i < 8 ? i : 0,
            child: _Row(
              icon: Icons.local_gas_station_rounded,
              title: s.id.isEmpty
                  ? 'Fuel sale'
                  : 'Sale ${s.id.length <= 6 ? s.id : s.id.substring(0, 6)}',
              sub: [
                fuelStamp(s.at),
                if (s.badges.isNotEmpty) 'Badge: ${s.badges}'
              ].where((e) => e.isNotEmpty).join(' · '),
              amount: formatNairaPrecise(s.amount),
              detail: fuelLitres(s.litres),
              onTap: s.id.isEmpty ? null : () => _open(s.id),
              onMore: s.id.isEmpty ? null : () => _actions(s.id),
            ),
          );
        },
      ),
    );
  }

  Widget _martList(AppTokens t) {
    if (_martLoading && _mart.isEmpty) return const FuelListSkeleton();
    if (_mart.isEmpty)
      return const FuelMessage(title: 'No mini mart sales yet');
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
          AppTokens.s16, AppTokens.s4, AppTokens.s16, AppTokens.s32),
      itemCount: _mart.length,
      separatorBuilder: (_, __) => const SizedBox(height: AppTokens.s8),
      itemBuilder: (context, i) {
        final s = _mart[i];
        return StaggerIn(
          index: i < 8 ? i : 0,
          child: _Row(
            icon: Icons.storefront_outlined,
            title:
                'Mini mart ${s.id.length <= 6 ? s.id : s.id.substring(0, 6)}',
            sub: fuelStamp(s.at),
            amount: formatNairaPrecise(s.amount),
            detail: '${s.items} ${s.items == 1 ? 'item' : 'items'}',
            onTap: s.id.isEmpty ? null : () => _open(s.id),
            onMore: s.id.isEmpty ? null : () => _actions(s.id),
          ),
        );
      },
    );
  }

  Widget _uploadList(AppTokens t) {
    if (_uploadsLoading && _uploads.isEmpty) return const FuelListSkeleton();
    if (_uploads.isEmpty)
      return const FuelMessage(title: 'No daily uploads yet');
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
          AppTokens.s16, AppTokens.s4, AppTokens.s16, AppTokens.s32),
      itemCount: _uploads.length,
      separatorBuilder: (_, __) => const SizedBox(height: AppTokens.s8),
      itemBuilder: (context, i) {
        final u = _uploads[i];
        final readings = [
          if (u.digital != null) 'Digital ${fuelLitres(u.digital!)}',
          if (u.analog != null) 'Analog ${fuelLitres(u.analog!)}',
        ].join(' · ');
        return StaggerIn(
          index: i < 8 ? i : 0,
          child: _Row(
            icon: Icons.cloud_upload_outlined,
            title: 'Pump ${u.pump} · ${u.product}',
            sub: [
              fuelStamp(u.at),
              u.operator,
              if (readings.isNotEmpty) readings
            ].where((e) => e.isNotEmpty).join(' · '),
            amount: formatNairaPrecise(u.amount),
            detail: fuelLitres(u.soldLitres),
          ),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
      {required this.icon,
      required this.title,
      required this.sub,
      required this.amount,
      required this.detail,
      this.onTap,
      this.onMore});
  final IconData icon;
  final String title;
  final String sub;
  final String amount;
  final String detail;
  final VoidCallback? onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ManageCard(
      onTap: onTap,
      semanticLabel: '$title, $amount, $detail',
      padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12,
          onMore == null ? AppTokens.s16 : AppTokens.s4, AppTokens.s12),
      child: Row(children: [
        Icon(icon, color: t.inkMuted, size: 22),
        const SizedBox(width: AppTokens.s12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.sans(
                    size: 15, weight: FontWeight.w800, color: t.ink)),
            if (sub.isNotEmpty)
              Text(sub,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.sans(size: 12, color: t.inkMuted)),
          ]),
        ),
        const SizedBox(width: AppTokens.s8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(amount,
              style: AppType.mono(
                  size: 15, weight: FontWeight.w700, color: t.ink)),
          Text(detail, style: AppType.mono(size: 12, color: t.inkMuted)),
        ]),
        if (onMore != null)
          ManageIconButton(
              tooltip: 'Receipt actions',
              icon: Icon(Icons.more_vert_rounded, color: t.inkMuted),
              onPressed: onMore!),
      ]),
    );
  }
}

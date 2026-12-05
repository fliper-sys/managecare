import 'dart:io';

import '../../../shared_features/active_profile.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../business_profiles/business_profiles.dart';
import '../../../data/repositories/sales_repository_supabase.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/motion.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../stock/stock_filter.dart' show qtyLabel;
import 'report_csv.dart';
import 'report_data.dart';

/// Retail sales report on v2: a period picker, a hero total with the change
/// against the period before, and breakdowns by payment method, store and
/// product. Reached as the Reports tab of the retail shell or through the
/// store-reports route under `UiV2Switch`.
///
/// Counts completed sales only, like the Retail home. Exports (PDF, CSV) stay
/// on the existing reports provider and are not part of this screen yet.
class RetailReportsScreen extends StatelessWidget {
  const RetailReportsScreen({super.key, this.embedded = false});

  /// True when shown as a tab: no back button.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const SizedBox.shrink();
    return TenantScope(tenantId: id, child: _ReportsBody(businessId: id, embedded: embedded));
  }
}

class _ReportsBody extends StatefulWidget {
  const _ReportsBody({required this.businessId, required this.embedded});
  final String businessId;
  final bool embedded;
  @override
  State<_ReportsBody> createState() => _ReportsBodyState();
}

class _ReportsBodyState extends State<_ReportsBody> {
  ReportPeriod _period = ReportPeriod.last7;
  ReportRange? _custom;
  ReportData? _data;
  Object? _error;
  bool _loading = true;
  int _gen = 0; // drops answers that arrive after a newer request

  @override
  void initState() {
    super.initState();
    _load();
  }

  ReportRange get _range => ReportRange.of(_period, DateTime.now(), custom: _custom);

  Future<void> _export() async {
    final d = _data;
    if (d == null || d.count == 0) return;
    try {
      final name = context.read<BusinessProvider>().currentBusiness?.name ?? '';
      final dir = await getTemporaryDirectory();
      String ymd(DateTime x) => '${x.year}${x.month.toString().padLeft(2, '0')}${x.day.toString().padLeft(2, '0')}';
      final file = File('${dir.path}/sales_${ymd(d.range.start)}_${ymd(d.range.end)}.csv');
      await file.writeAsString(reportCsv(d, businessName: name));
      await Share.shareXFiles([XFile(file.path, mimeType: 'text/csv')], subject: 'Sales report');
    } catch (_) {
      if (mounted) notify(context, 'Could not export', subtitle: 'Try again in a moment.', badge: 'REPORT', tone: IslandTone.warn);
    }
  }

  Future<void> _load() async {
    final gen = ++_gen;
    final range = _range;
    final stores = {for (final s in context.read<RetailProvider>().stores) s.id: s.name};
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prev = range.previous;
      final rows = await SalesRepositorySupabase().fetchSales(
        businessId: widget.businessId,
        start: prev.start,
        end: DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59),
      );
      if (!mounted || gen != _gen) return;
      setState(() {
        _data = ReportData.fromRows(rows, range, storeName: (id) => stores[id] ?? 'Store');
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _choose(ReportPeriod p) {
    if (p == _period && p != ReportPeriod.custom) return;
    setState(() => _period = p);
    _load();
  }

  Future<void> _pickCustom() async {
    final t = AppTokens.of(context);
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: now,
      initialDateRange: _custom == null ? null : DateTimeRange(start: _custom!.start, end: _custom!.end),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: Theme.of(ctx).colorScheme.copyWith(primary: t.brand, onPrimary: t.onBrand, surface: t.surface, onSurface: t.ink),
        ),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      _custom = ReportRange(picked.start, picked.end);
      _period = ReportPeriod.custom;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final accent = profile.accent;
    return Scaffold(
      body: AmbientBackground(
        maxContentWidth: 720,
        accent: accent,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                if (widget.embedded)
                  const SizedBox(width: AppTokens.s12)
                else
                  ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                Expanded(child: Text('Reports', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ManageIconButton(tooltip: 'Export CSV', icon: Icon(Icons.ios_share_rounded, color: t.ink), onPressed: (_data == null || _data!.count == 0) ? null : _export),
                ManageIconButton(tooltip: 'Refresh report', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: _loading ? null : _load),
              ]),
            ),
            const SizedBox(height: AppTokens.s8),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                children: [
                  ManageChip(label: 'Today', on: _period == ReportPeriod.today, accent: accent, onTap: () => _choose(ReportPeriod.today)),
                  ManageChip(label: '7 days', on: _period == ReportPeriod.last7, accent: accent, onTap: () => _choose(ReportPeriod.last7)),
                  ManageChip(label: 'This month', on: _period == ReportPeriod.month, accent: accent, onTap: () => _choose(ReportPeriod.month)),
                  ManageChip(
                    label: _period == ReportPeriod.custom && _custom != null ? rangeLabel(_custom!) : 'Pick dates',
                    icon: Icons.date_range_rounded,
                    on: _period == ReportPeriod.custom,
                    accent: accent,
                    onTap: _pickCustom,
                  ),
                ],
              ),
            ),
            Expanded(child: _content(t, accent, profile)),
          ]),
        ),
      ),
    );
  }

  Widget _content(AppTokens t, Color accent, BusinessProfile profile) {
    if (_loading && _data == null) return const _ReportSkeleton();
    if (_error != null && _data == null) {
      return _Message(
        title: 'Could not load the report',
        body: '$_error',
        action: 'Try again',
        onAction: _load,
      );
    }
    final d = _data!;
    var i = 0;
    Widget stag(Widget w) => StaggerIn(index: i++, child: Padding(padding: const EdgeInsets.only(bottom: AppTokens.s12), child: w));

    return RefreshIndicator(
      onRefresh: _load,
      color: accent,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: _loading ? 0.55 : 1,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s24),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.s12),
                child: StatusChip(label: 'Could not refresh, showing the last report', tone: StatusTone.warning),
              ),
            stag(HeroKpiCard(
              // A new key per period restarts the count-up and the line drawing.
              key: ValueKey('${_period.name}-${d.range.start}-${d.range.end}'),
              accent: accent,
              label: 'Sales',
              amount: d.total,
              format: formatNaira,
              deltaLabel: d.hasPrevious ? '${d.deltaPercent >= 0 ? '+' : '−'}${d.deltaPercent.abs().toStringAsFixed(1)}% vs previous ${d.range.days == 1 ? 'day' : '${d.range.days} days'}' : 'No earlier sales to compare',
              subline: '${d.count} ${d.count == 1 ? 'sale' : 'sales'} · avg ${formatNaira(d.average)}',
              spark: d.daily,
              footerLeft: rangeLabel(d.range),
              footerRight: d.bestDay == null ? '' : 'Best day ${shortDay(d.bestDay!)}',
            )),
            if (d.count == 0)
              stag(ManageCard(
                child: Column(children: [
                  Text('No sales in this period', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                  const SizedBox(height: AppTokens.s8),
                  Text('Completed sales will appear here as they are recorded.', textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
                ]),
              ))
            else ...[
              stag(_Breakdown(title: 'Payment methods', slices: d.payments, total: d.total, accent: accent)),
              if (d.stores.length > 1 || (d.stores.length == 1 && d.stores.first.label != 'Unassigned'))
                stag(_Breakdown(title: 'Stores', slices: d.stores, total: d.total, accent: accent)),
              if (d.products.isNotEmpty) stag(_TopProducts(products: d.products, accent: accent)),
            ],
          ],
        ),
      ),
    );
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "10 Nov" for one day, "4 Nov – 10 Nov" for a range.
String rangeLabel(ReportRange r) =>
    r.days == 1 ? shortDay(r.start) : '${shortDay(r.start)} – ${shortDay(r.end)}';

String shortDay(DateTime d) => '${d.day} ${_months[d.month - 1]}';

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.title, required this.slices, required this.total, required this.accent});
  final String title;
  final List<Slice> slices;
  final double total;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ManageCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(title, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
        const SizedBox(height: AppTokens.s12),
        for (final s in slices)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.s12),
            child: _ShareBar(label: s.label, amount: s.amount, count: s.count, fraction: total <= 0 ? 0 : s.amount / total, accent: accent),
          ),
      ]),
    );
  }
}

class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.label, required this.amount, required this.count, required this.fraction, required this.accent});
  final String label;
  final double amount;
  final int count;
  final double fraction;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pct = (fraction * 100);
    return Semantics(
      label: '$label, ${formatNaira(amount)}, ${pct.toStringAsFixed(0)} percent, $count ${count == 1 ? 'sale' : 'sales'}',
      excludeSemantics: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))),
          Text(formatNaira(amount), style: AppType.mono(size: 14, weight: FontWeight.w700, color: t.ink)),
          const SizedBox(width: AppTokens.s8),
          SizedBox(width: 44, child: Text('${pct.toStringAsFixed(pct >= 10 || pct == 0 ? 0 : 1)}%', textAlign: TextAlign.right, style: AppType.mono(size: 12, color: t.inkMuted))),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 8,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: fraction.clamp(0, 1).toDouble()),
              duration: Motion.scaled(context, const Duration(milliseconds: 700)),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => Stack(children: [
                Positioned.fill(child: ColoredBox(color: t.line)),
                FractionallySizedBox(widthFactor: v, child: ColoredBox(color: accent)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _TopProducts extends StatelessWidget {
  const _TopProducts({required this.products, required this.accent});
  final List<ProductSlice> products;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final top = products.first.revenue;
    return ManageCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text('Top products', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
        const SizedBox(height: AppTokens.s12),
        for (final p in products)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.s12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))),
                Text(formatNaira(p.revenue), style: AppType.mono(size: 14, weight: FontWeight.w700, color: t.ink)),
              ]),
              const SizedBox(height: 2),
              Text('${qtyLabel(p.quantity)} sold', style: AppType.sans(size: 12, color: t.inkMuted)),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 6,
                  child: Stack(children: [
                    Positioned.fill(child: ColoredBox(color: t.line)),
                    FractionallySizedBox(widthFactor: top <= 0 ? 0 : (p.revenue / top).clamp(0, 1).toDouble(), child: ColoredBox(color: accent)),
                  ]),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _ReportSkeleton extends StatelessWidget {
  const _ReportSkeleton();
  @override
  Widget build(BuildContext context) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppTokens.s16),
        children: const [
          SkeletonBlock(height: 200, radius: AppTokens.rCard),
          SizedBox(height: AppTokens.s12),
          SkeletonBlock(height: 150, radius: AppTokens.rCard),
          SizedBox(height: AppTokens.s12),
          SkeletonBlock(height: 150, radius: AppTokens.rCard),
        ],
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.title, required this.body, required this.action, required this.onAction});
  final String title, body, action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.s32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, textAlign: TextAlign.center, style: AppType.sans(size: 17, weight: FontWeight.w800, color: t.ink)),
          const SizedBox(height: AppTokens.s8),
          Text(body, textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, color: t.inkMuted)),
          const SizedBox(height: AppTokens.s16),
          TactilePressable(
            onTap: onAction,
            semanticLabel: action,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 160),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s24),
              decoration: BoxDecoration(color: t.brand, borderRadius: BorderRadius.circular(AppTokens.rControl)),
              child: Text(action, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.onBrand)),
            ),
          ),
        ]),
      ),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/utils/inventory_utils.dart';
import '../../../data/repositories/procurement_repository.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/business_provider.dart';
import '../../../services/report_export_service.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import 'procurement_history_math.dart';

/// Procurement history on v2. One screen for both the all-business view and
/// the bakery view (`bakery: true`, bakery purchases only, searchable by
/// supplier, baker and sales rep). Search, date range, day totals, details,
/// and CSV / PDF export are kept. Refreshes every 15 s while visible.
class ProcurementHistoryV2Screen extends StatelessWidget {
  const ProcurementHistoryV2Screen({super.key, this.bakery = false});
  final bool bakery;

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: Center(child: Text('No business selected')));
    return TenantScope(tenantId: id, child: _Body(businessId: id, bakery: bakery));
  }
}

class _Body extends StatefulWidget {
  const _Body({required this.businessId, required this.bakery});
  final String businessId;
  final bool bakery;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _repo = ProcurementRepository();
  final _search = TextEditingController();
  List<Map<String, dynamic>>? _all;
  String? _error;
  String _query = '';
  DateTimeRange? _range;
  Timer? _poll;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) _load(quiet: true);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final rows = await _repo.fetchProcurements(businessId: widget.businessId, sourceType: widget.bakery ? 'bakery' : null);
      if (mounted) {
        setState(() {
          _all = rows;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted && !quiet && _all == null) setState(() => _error = 'Error loading procurements');
    }
  }

  DateTimeRange2? get _range2 => _range == null ? null : DateTimeRange2(_range!.start, _range!.end);

  List<Map<String, dynamic>> get _visible => visibleProcurements(_all ?? const [], query: _query, range: _range2, bakery: widget.bakery);

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(context: context, firstDate: DateTime(now.year - 5), lastDate: DateTime(now.year + 1), initialDateRange: _range);
    if (r != null && mounted) setState(() => _range = r);
  }

  String get _label => widget.bakery ? 'Bakery procurements' : 'Procurements';

  Future<void> _copyCsv() async {
    final docs = _visible;
    if (docs.isEmpty) return notify(context, 'Nothing to export', tone: IslandTone.info);
    await Clipboard.setData(ClipboardData(text: _repo.procurementsToCsv(docs)));
    if (mounted) notify(context, 'CSV copied', subtitle: '${docs.length} procurement${docs.length == 1 ? '' : 's'}', tone: IslandTone.ok);
  }

  Future<void> _shareCsv() async {
    final docs = _visible;
    if (docs.isEmpty) return notify(context, 'Nothing to export', tone: IslandTone.info);
    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/${widget.bakery ? 'bakery_' : ''}procurements_${DateTime.now().millisecondsSinceEpoch}.csv';
      await File(path).writeAsString(_repo.procurementsToCsv(docs));
      await Share.shareXFiles([XFile(path)], text: '$_label CSV');
    } catch (e) {
      if (mounted) notify(context, 'Could not export CSV', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _sharePdf() async {
    final docs = _visible;
    if (docs.isEmpty) return notify(context, 'Nothing to export', tone: IslandTone.info);
    final name = context.read<BusinessProvider>().currentBusiness?.name ?? (widget.bakery ? 'Bakery' : '');
    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/${widget.bakery ? 'bakery_' : ''}procurements_${DateTime.now().millisecondsSinceEpoch}.pdf';
      final ok = await ReportExportService().exportProcurementsPdf(filePath: path, businessName: name, procurements: pdfRows(docs));
      if (!mounted) return;
      if (ok) {
        await Share.shareXFiles([XFile(path)], text: '$_label Report');
      } else {
        notify(context, 'Failed to generate PDF', tone: IslandTone.warn);
      }
    } catch (e) {
      if (mounted) notify(context, 'Could not export PDF', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _exportMenu() => showActionSheet(context, title: 'Export', items: [
        ActionSheetItem(icon: Icons.copy_rounded, label: 'Copy CSV', onTap: _copyCsv),
        ActionSheetItem(icon: Icons.table_chart_outlined, label: 'Share CSV file', onTap: _shareCsv),
        ActionSheetItem(icon: Icons.picture_as_pdf_outlined, label: 'Export PDF', onTap: _sharePdf),
      ]);

  void _open(Map<String, dynamic> p) => showManageSheet<void>(context, title: 'Procurement ${p['id'] ?? ''}', builder: (_) => _Detail(data: p, bakery: widget.bakery));

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final all = _all;
    final days = all == null ? const <ProcurementDay>[] : groupByDay(_visible);
    final dateFmt = DateFormat.yMMMd();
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
                    Expanded(child: Text(widget.bakery ? 'Bakery procurements' : 'Procurement history', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                    ManageIconButton(tooltip: 'Export', icon: Icon(Icons.ios_share_rounded, color: t.ink), onPressed: _exportMenu),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
                  child: ManageField(
                    controller: _search,
                    accent: accent,
                    hint: widget.bakery ? 'Search id, supplier, baker or sales rep' : 'Search product name or procurement id',
                    prefixIcon: Icons.search_rounded,
                    onChanged: (v) {
                      _debounce?.cancel();
                      _debounce = Timer(const Duration(milliseconds: 200), () {
                        if (mounted) setState(() => _query = v);
                      });
                    },
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16), children: [
                    ManageChip(label: _range == null ? 'Any date' : '${dateFmt.format(_range!.start)} → ${dateFmt.format(_range!.end)}', icon: Icons.event_outlined, on: _range != null, accent: accent, onTap: _pickRange),
                    if (_range != null) ManageChip(label: 'Clear', icon: Icons.close_rounded, on: false, accent: accent, onTap: () => setState(() => _range = null)),
                  ]),
                ),
                Expanded(
                  child: all == null
                      ? (_error != null
                          ? Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(_error!, style: AppType.sans(size: 14, color: t.inkMuted)),
                              const SizedBox(height: AppTokens.s12),
                              ManageChip(label: 'Retry', icon: Icons.refresh_rounded, on: true, accent: accent, onTap: _load),
                            ])))
                          : ListView.builder(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(AppTokens.s16), itemCount: 5, itemBuilder: (_, __) => const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: SkeletonBlock(height: 76))))
                      : RefreshIndicator(
                          onRefresh: _load,
                          color: accent,
                          child: days.isEmpty
                              ? ListView(children: [
                                  Padding(
                                    padding: const EdgeInsets.all(AppTokens.s32),
                                    child: Center(child: Text(widget.bakery ? 'No bakery procurements found' : 'No procurements found', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink))),
                                  ),
                                ])
                              : ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s32),
                                  itemCount: days.length,
                                  itemBuilder: (_, i) => _DaySection(day: days[i], bakery: widget.bakery, onOpen: _open),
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

class _DaySection extends StatelessWidget {
  const _DaySection({required this.day, required this.bakery, required this.onOpen});
  final ProcurementDay day;
  final bool bakery;
  final void Function(Map<String, dynamic>) onOpen;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: AppTokens.s8),
          child: Row(children: [
            Expanded(child: Text(DateFormat.yMMMd().format(day.day), style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.ink))),
            Text('${formatNairaPrecise(day.totalCost)} · ${formatInventoryQuantity(day.totalQuantity)} units', style: AppType.mono(size: 12, color: t.inkMuted)),
          ]),
        ),
        for (final p in day.rows)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.s8),
            child: ManageCard(
              onTap: () => onOpen(p),
              semanticLabel: 'Procurement ${p['id']}',
              padding: const EdgeInsets.all(AppTokens.s16),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Procurement ${p['id'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
                    const SizedBox(height: 2),
                    Text(
                      bakery ? bakerySummary(p, ((p['items'] as List?) ?? const []).length) : '${DateFormat.jm().format(procurementTime(p))}${createdByLabel(p).isNotEmpty ? ' · ${createdByLabel(p)}' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.sans(size: 12, color: t.inkMuted),
                    ),
                  ]),
                ),
                const SizedBox(width: AppTokens.s8),
                Text(formatNairaPrecise(costOf(p)), style: AppType.mono(size: 14, weight: FontWeight.w800, color: t.ink)),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.data, required this.bakery});
  final Map<String, dynamic> data;
  final bool bakery;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final items = ((data['items'] as List?) ?? const []).map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{}).toList();
    String v(Object? x) => (x ?? '').toString().trim();
    Widget row(String k, String val) => val.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.s4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 96, child: Text(k, style: AppType.sans(size: 12, color: t.inkMuted))),
              Expanded(child: Text(val, style: AppType.sans(size: 14, color: t.ink))),
            ]),
          );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      row('Date', DateFormat.yMMMd().add_jm().format(procurementTime(data))),
      row('Supplier', v(data['supplierName'])),
      row('Invoice', v(data['invoiceRef'])),
      row('Created by', createdByLabel(data)),
      row('Store', v(data['storeName'])),
      row('Baker', v(data['bakerName'])),
      row('Sales rep', v(data['salesRepName'])),
      const SizedBox(height: AppTokens.s12),
      Text('Items', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
      const SizedBox(height: AppTokens.s8),
      for (final m in items)
        Padding(
          padding: const EdgeInsets.only(bottom: AppTokens.s12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(v(m['name']).isEmpty ? 'Unnamed item' : v(m['name']), style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))),
              Text(formatNairaPrecise(_n(m['total'] ?? m['purchaseTotal'])), style: AppType.mono(size: 13, weight: FontWeight.w800, color: t.ink)),
            ]),
            Text('Qty ${formatInventoryQuantity(_n(m['quantity']))} ${v(m['unit'])} · ${formatNairaPrecise(_n(m['cost']))} each', style: AppType.sans(size: 12, color: t.inkMuted)),
            if (v(m['purchaseUnit']).isNotEmpty)
              Text(
                'Bought ${formatInventoryQuantity(_n(m['purchaseQuantity']))} ${v(m['purchaseUnit'])} at ${formatNairaPrecise(_n(m['purchaseUnitCost']))}${bakery ? ' · ${formatNairaPrecise(costPerKg(m))} per kg' : ''}',
                style: AppType.sans(size: 12, color: t.inkMuted),
              ),
            if (v(m['batchLabel']).isNotEmpty) Text('Batch ${v(m['batchLabel'])}', style: AppType.sans(size: 12, color: t.inkMuted)),
          ]),
        ),
      const Divider(),
      Row(children: [
        Expanded(child: Text('${formatInventoryQuantity(qtyOf(data))} units', style: AppType.sans(size: 13, color: t.inkMuted))),
        Text(formatNairaPrecise(costOf(data)), style: AppType.mono(size: 16, weight: FontWeight.w800, color: t.ink)),
      ]),
    ]);
  }

  static double _n(Object? x) => x is num ? x.toDouble() : (double.tryParse('$x') ?? 0.0);
}

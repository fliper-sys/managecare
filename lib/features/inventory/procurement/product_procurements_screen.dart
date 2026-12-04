import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/inventory_utils.dart';
import '../../../data/repositories/procurement_repository.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../shared_features/active_profile.dart';
import 'procurement_history_math.dart';

/// Every purchase of one product, newest first. Tap one to see the batch it
/// belonged to. Pull to refresh.
class ProductProcurementsV2Screen extends StatefulWidget {
  const ProductProcurementsV2Screen({super.key, required this.businessId, required this.productId, this.productName = ''});
  final String businessId;
  final String productId;
  final String productName;
  @override
  State<ProductProcurementsV2Screen> createState() => _State();
}

class _State extends State<ProductProcurementsV2Screen> {
  final _repo = ProcurementRepository();
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _repo.productProcurementsStream(businessId: widget.businessId, productId: widget.productId).first;
      rows.sort((a, b) => procurementTime(b).compareTo(procurementTime(a)));
      if (mounted) {
        setState(() {
          _rows = rows;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted && _rows == null) setState(() => _error = 'Error loading procurements');
    }
  }

  void _openBatch(String id) => showManageSheet<void>(context, title: 'Procurement $id', builder: (_) => _Batch(repo: _repo, businessId: widget.businessId, id: id));

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final rows = _rows;
    final fmt = DateFormat.yMMMd().add_jm();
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
                    Expanded(child: Text(widget.productName.isNotEmpty ? widget.productName : widget.productId, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                  ]),
                ),
                Padding(padding: const EdgeInsets.fromLTRB(AppTokens.s16, 0, AppTokens.s16, AppTokens.s8), child: Align(alignment: Alignment.centerLeft, child: Text('Purchase history', style: AppType.sans(size: 12, color: t.inkMuted)))),
                Expanded(
                  child: rows == null
                      ? (_error != null
                          ? Center(child: Text(_error!, style: AppType.sans(size: 14, color: t.inkMuted)))
                          : ListView.builder(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(AppTokens.s16), itemCount: 5, itemBuilder: (_, __) => const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: SkeletonBlock(height: 64))))
                      : RefreshIndicator(
                          onRefresh: _load,
                          color: accent,
                          child: rows.isEmpty
                              ? ListView(children: [Padding(padding: const EdgeInsets.all(AppTokens.s32), child: Center(child: Text('No procurement records for this product', textAlign: TextAlign.center, style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink))))])
                              : ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, 0, AppTokens.s16, AppTokens.s32),
                                  itemCount: rows.length,
                                  itemBuilder: (_, i) {
                                    final d = rows[i];
                                    final qty = (d['quantity'] as num?) ?? 0;
                                    final cost = ((d['cost'] ?? 0) as num).toDouble();
                                    final total = ((d['total'] ?? (qty.toDouble() * cost)) as num).toDouble();
                                    final batch = (d['procurementId'] ?? '').toString();
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                      child: ManageCard(
                                        onTap: batch.isEmpty ? null : () => _openBatch(batch),
                                        semanticLabel: 'Purchase of ${formatInventoryQuantity(qty)}',
                                        padding: const EdgeInsets.all(AppTokens.s16),
                                        child: Row(children: [
                                          Expanded(
                                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                              Text('${formatInventoryQuantity(qty)} × ${formatNairaPrecise(cost)}', style: AppType.mono(size: 14, weight: FontWeight.w700, color: t.ink)),
                                              Text('${batch.isNotEmpty ? 'Batch $batch · ' : ''}${fmt.format(procurementTime(d))}', maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
                                            ]),
                                          ),
                                          Text(formatNairaPrecise(total), style: AppType.mono(size: 14, weight: FontWeight.w800, color: t.ink)),
                                        ]),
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
      ),
    );
  }
}

class _Batch extends StatelessWidget {
  const _Batch({required this.repo, required this.businessId, required this.id});
  final ProcurementRepository repo;
  final String businessId;
  final String id;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return FutureBuilder<Map<String, dynamic>?>(
      future: repo.getProcurementById(businessId: businessId, procurementId: id),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(AppTokens.s16), child: SkeletonBlock(height: 120));
        final d = snap.data;
        if (snap.hasError || d == null) return Padding(padding: const EdgeInsets.all(AppTokens.s16), child: Text('Not found', style: AppType.sans(size: 14, color: t.inkMuted)));
        double n(Object? x) => x is num ? x.toDouble() : (double.tryParse('$x') ?? 0.0);
        final items = (d['items'] as List?) ?? const [];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(DateFormat.yMMMd().add_jm().format(procurementTime(d)), style: AppType.sans(size: 13, color: t.inkMuted)),
          const SizedBox(height: AppTokens.s12),
          for (final it in items)
            if (it is Map)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.s8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((it['name'] ?? '').toString(), style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
                      Text('Qty ${formatInventoryQuantity(n(it['quantity']))} · ${formatNairaPrecise(n(it['cost']))} each', style: AppType.sans(size: 12, color: t.inkMuted)),
                    ]),
                  ),
                  Text(formatNairaPrecise(n(it['total'])), style: AppType.mono(size: 13, weight: FontWeight.w800, color: t.ink)),
                ]),
              ),
          const Divider(),
          Row(children: [
            Expanded(child: Text('${formatInventoryQuantity(n(d['totalQuantity']))} units', style: AppType.sans(size: 13, color: t.inkMuted))),
            Text(formatNairaPrecise(n(d['totalCost'])), style: AppType.mono(size: 16, weight: FontWeight.w800, color: t.ink)),
          ]),
        ]);
      },
    );
  }
}

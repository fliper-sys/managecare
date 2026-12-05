import 'package:flutter/material.dart';
import '../../../shared_features/active_profile.dart';
import 'package:provider/provider.dart';

import '../../../business_profiles/business_profiles.dart';
import '../../../core/utils/datetime_utils.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/v2_route.dart';
import '../../../presentation/sales/screens/receipt_detail_screen.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/sale_actions.dart';
import '../history/sale_permissions.dart';
import '../history/sale_summary.dart';
import '../refund/retail_refund_screen.dart';
import 'sale_detail_data.dart';

/// One sale on v2: what was sold and at what price, discount, tax, how it was
/// paid, who sold it, and any refunds, with Print or share and Refund.
///
/// Shows the sale it was given at once, then refetches it so refund status is
/// current (another till may have refunded part of it). Email and PDF receipts
/// are still on the old receipt screen, reached from "More receipt options".
class RetailSaleDetailScreen extends StatelessWidget {
  const RetailSaleDetailScreen({super.key, required this.sale});
  final Map<String, dynamic> sale;

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const SizedBox.shrink();
    return TenantScope(tenantId: id, child: _DetailBody(sale: sale));
  }
}

class _DetailBody extends StatefulWidget {
  const _DetailBody({required this.sale});
  final Map<String, dynamic> sale;
  @override
  State<_DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends State<_DetailBody> {
  late Map<String, dynamic> _sale = widget.sale;
  bool _refreshing = false;

  /// Set after a refund so the list that opened this screen reloads.
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final id = (_sale['id'] ?? '').toString();
    if (id.isEmpty || _sale['pendingSync'] == true) return;
    setState(() => _refreshing = true);
    try {
      final fresh = await context.read<RetailProvider>().getSaleById(id);
      if (fresh != null && mounted) setState(() => _sale = {..._sale, ...fresh});
    } catch (_) {
      // Keep what we have.
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _refund() async {
    final result = await Navigator.of(context).push(v2Route<dynamic>((_) => RetailRefundScreen(sale: _sale)));
    if (result != null && mounted) {
      _changed = true;
      await _refresh();
    }
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String _when(DateTime d) {
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${_months[d.month - 1]} ${d.year} · $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final accent = profile.accent;
    final d = SaleDetail.fromMap(_sale);
    final summary = SaleSummary.fromMap(_sale, index: 0);
    final at = _sale['createdAt'] == null ? null : parseTimestamp(_sale['createdAt']);
    final stores = context.read<RetailProvider>().stores;
    final storeName = d.storeId == null ? null : stores.where((s) => s.id == d.storeId).map((s) => s.name).firstOrNull;
    final pending = _sale['pendingSync'] == true;
    final allowed = canRefundOrDeleteSales(context.read<AuthProvider>());
    final canRefund = allowed && !d.isFullyRefunded && !pending;

    final (statusLabel, tone) = switch (d.status.toLowerCase()) {
      'refunded' => ('Refunded', StatusTone.danger),
      'partially_refunded' => ('Partly refunded', StatusTone.warning),
      'completed' => ('Completed', StatusTone.success),
      '' => ('', StatusTone.neutral),
      final s => (s[0].toUpperCase() + s.substring(1), StatusTone.neutral),
    };

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
      body: AmbientBackground(
        maxContentWidth: 720,
        accent: accent,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).pop(_changed)),
                Expanded(child: Text(summary.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                if (_refreshing) const Padding(padding: EdgeInsets.all(AppTokens.s12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
              ]),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16),
                children: [
                  ManageCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        if (statusLabel.isNotEmpty) StatusChip(label: statusLabel, tone: tone),
                        if (pending) ...[const SizedBox(width: AppTokens.s8), const StatusChip(label: 'Not uploaded yet', tone: StatusTone.info)],
                      ]),
                      const SizedBox(height: AppTokens.s12),
                      OdometerText(value: d.paid, format: formatNairaPrecise, style: AppType.mono(size: 30, weight: FontWeight.w700, color: t.ink)),
                      if (at != null) Text(_when(at), style: AppType.sans(size: 13, color: t.inkMuted)),
                      if (d.hasRefund) ...[
                        const SizedBox(height: AppTokens.s8),
                        Text('Refunded ${formatNairaPrecise(d.refunded)}  ·  Net ${formatNairaPrecise(d.net)}', style: AppType.mono(size: 13, color: t.warning)),
                      ],
                    ]),
                  ),
                  const SizedBox(height: AppTokens.s12),
                  ManageCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _title(t, 'Items'),
                      if (d.lines.isEmpty) Text('No item details on this sale', style: AppType.sans(size: 14, color: t.inkMuted)),
                      for (final l in d.lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppTokens.s12),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(l.name, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
                                Text('${_qty(l.quantity)}${l.unit.isEmpty ? '' : ' ${l.unit}'} × ${formatNairaPrecise(l.unitPrice)}', style: AppType.mono(size: 12, color: t.inkMuted)),
                                if (l.returned > 0) Text('${_qty(l.returned)} returned', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.warning)),
                              ]),
                            ),
                            Text(formatNairaPrecise(l.total), style: AppType.mono(size: 14, weight: FontWeight.w700, color: t.ink)),
                          ]),
                        ),
                      Divider(color: t.line, height: AppTokens.s16),
                      _row(t, 'Subtotal', formatNairaPrecise(d.subtotal)),
                      if (d.discount > 0) _row(t, 'Discount', '−${formatNairaPrecise(d.discount)}'),
                      if (d.tax > 0) _row(t, 'Tax', formatNairaPrecise(d.tax)),
                      _row(t, 'Paid', formatNairaPrecise(d.paid), strong: true),
                      if (d.hasRefund) _row(t, 'Refunded', '−${formatNairaPrecise(d.refunded)}'),
                    ]),
                  ),
                  const SizedBox(height: AppTokens.s12),
                  ManageCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _title(t, 'Details'),
                      _row(t, 'Customer', d.customer),
                      if (d.soldBy != null) _row(t, 'Sold by', d.soldBy!),
                      if (storeName != null) _row(t, 'Store', storeName),
                      _row(t, 'Payment', d.payments.isEmpty ? d.paymentMethod : 'Split'),
                      for (final p in d.payments) _row(t, '   ${p.method}', formatNairaPrecise(p.amount)),
                      _row(t, 'Reference', d.reference),
                    ]),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s12),
              decoration: BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.line))),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Expanded(child: _Action(label: 'Print or share', icon: Icons.print_outlined, onTap: () => showSaleReceiptSheet(context, _sale, amount: d.paid))),
                  const SizedBox(width: AppTokens.s8),
                  Expanded(child: _Action(label: allowed ? 'Refund' : 'Refund (managers only)', icon: Icons.undo_rounded, danger: true, onTap: canRefund ? _refund : null)),
                ]),
                const SizedBox(height: AppTokens.s8),
                TactilePressable(
                  onTap: () => Navigator.of(context).push(v2Route<void>((_) => ReceiptDetailScreen(saleData: _sale))),
                  semanticLabel: 'More receipt options, email or PDF',
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    child: Text('More receipt options (email, PDF)', style: AppType.sans(size: 13, weight: FontWeight.w700, color: t.inkMuted)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    ),
    );
  }

  String _qty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toString();

  Widget _title(AppTokens t, String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppTokens.s12),
        child: Semantics(header: true, child: Text(text, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
      );

  Widget _row(AppTokens t, String label, String value, {bool strong = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(label, style: AppType.sans(size: 13, weight: strong ? FontWeight.w800 : FontWeight.w500, color: t.inkMuted))),
          const SizedBox(width: AppTokens.s12),
          Flexible(child: Text(value, textAlign: TextAlign.right, style: AppType.mono(size: 13, weight: strong ? FontWeight.w700 : FontWeight.w500, color: t.ink))),
        ]),
      );
}

class _Action extends StatelessWidget {
  const _Action({required this.label, required this.icon, required this.onTap, this.danger = false});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final tone = danger ? t.danger : t.ink;
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: danger ? t.danger : t.line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: tone),
            const SizedBox(width: AppTokens.s8),
            Text(label, style: AppType.sans(size: 14, weight: FontWeight.w700, color: tone)),
          ]),
        ),
      ),
    );
  }
}

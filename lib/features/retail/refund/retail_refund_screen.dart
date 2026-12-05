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
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/sale_permissions.dart';
import '../history/sale_summary.dart';
import '../credit/credit_repository.dart';
import 'refund_math.dart';

/// Retail return and refund on v2. Opens with `Navigator.push` and pops with
/// the recorded return data (null when nothing was refunded), like the old
/// `ReturnRefundScreen`, so callers that reload on a result keep working.
///
/// Same server call as before (`RetailProvider.processReturn`), with these
/// differences, all in `refund_math.dart`:
///  - the refund is scaled to what was paid, so a discount or tax is not
///    ignored, and a full return refunds exactly what is left;
///  - stock goes back in base units (a returned carton of 12 restores 12);
///  - once the return is recorded the screen never offers a retry. If putting
///    stock back fails, it says which items to adjust, because retrying would
///    refund the customer twice.
class RetailRefundScreen extends StatelessWidget {
  const RetailRefundScreen({super.key, required this.sale});
  final Map<String, dynamic> sale;

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const SizedBox.shrink();
    return TenantScope(tenantId: id, child: _RefundBody(sale: sale, businessId: id));
  }
}

class _RefundBody extends StatefulWidget {
  const _RefundBody({required this.sale, required this.businessId});
  final Map<String, dynamic> sale;
  final String businessId;
  @override
  State<_RefundBody> createState() => _RefundBodyState();
}

class _RefundBodyState extends State<_RefundBody> {
  late Map<String, dynamic> _sale = widget.sale;
  List<RefundLine> _lines = [];
  bool _loading = true;
  bool _processing = false;
  String _reason = '';
  final _other = TextEditingController();
  String _method = 'original';
  bool _excludeFromTotals = true;

  /// What the sale's customer owes now; null when there is no customer or it
  /// could not be checked. Store credit takes the refund off this debt.
  double? _owed;

  @override
  void initState() {
    super.initState();
    _loadFresh();
  }

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  /// Refetch first: another till may have refunded part of this sale since the
  /// list was loaded, and the remaining quantities must be current.
  Future<void> _loadFresh() async {
    final id = (_sale['id'] ?? '').toString();
    if (id.isNotEmpty) {
      try {
        final fresh = await context.read<RetailProvider>().getSaleById(id);
        if (fresh != null) _sale = fresh;
      } catch (_) {
        // Keep the copy we were given.
      }
    }
    final cid = (_sale['customerId'] ?? '').toString();
    if (cid.isNotEmpty) {
      try {
        _owed = (await CreditRepository(widget.businessId).standing(cid)).balance;
      } catch (_) {
        _owed = null;
      }
    }
    if (!mounted) return;
    setState(() {
      _lines = refundLines(_sale);
      _loading = false;
    });
  }

  double get _amount => refundAmount(_sale, _lines);
  String get _reasonFull => reasonText(_reason, _other.text);

  Future<void> _submit() async {
    if (_processing) return;
    if (!canRefundOrDeleteSales(context.read<AuthProvider>())) {
      notify(context, 'Not allowed', subtitle: managersOnlyHint, badge: 'ROLE', tone: IslandTone.warn);
      return;
    }
    final problem = refundProblem(_sale, _lines, _reason);
    if (problem != null) {
      notify(context, problem, badge: 'CHECK', tone: IslandTone.warn);
      return;
    }
    final picked = _lines.where((l) => l.selected > 0).toList();
    final amount = _amount;
    if (_method == 'credit' && ((_owed ?? 0) <= 0 || _owed! + 0.005 < amount)) {
      notify(context, 'Store credit not possible', subtitle: 'The customer owes less than this refund. Pick another method.', badge: 'CHECK', tone: IslandTone.warn);
      return;
    }
    final ok = await showManageDialog<bool>(
      context,
      title: 'Refund ${formatNairaPrecise(amount)}?',
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        for (final l in picked)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('${l.name}  ×  ${l.selected}', style: AppType.sans(size: 14, color: AppTokens.of(context).ink)),
          ),
      ]),
      actions: [
        const DialogAction('Refund', true, destructive: true),
        const DialogAction('Cancel', false),
      ],
    );
    if (ok != true || !mounted) return;

    setState(() => _processing = true);
    final retail = context.read<RetailProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final data = <String, dynamic>{
      'saleId': _sale['id'] ?? '',
      'businessId': widget.businessId,
      'reason': _reasonFull,
      'refundMethod': _method,
      'refundAmount': amount,
      'excludeFromTotals': _excludeFromTotals,
      'itemsReturned': [
        for (final l in picked)
          {'productId': l.productId, 'productName': l.name, 'quantity': l.selected, 'amount': l.unitPrice * l.selected},
      ],
      'processedAt': DateTime.now(),
      'processedBy': user?.fullName ?? 'Unknown',
      'processedById': user?.id,
      'enteredById': user?.id,
      'enteredByName': user?.fullName ?? user?.email ?? 'Unknown',
      'enteredByEmail': user?.email,
      'enteredByRole': user?.role,
      'saleReference': _sale['referenceId'] ?? _sale['receiptNumber'] ?? _sale['id'],
      'soldById': _sale['workerId'] ?? _sale['createdBy'] ?? _sale['cashierId'],
      'soldByName': _sale['workerName'] ?? _sale['cashierName'] ?? _sale['createdByName'] ?? _sale['soldBy'],
      'customerId': _sale['customerId'],
      'customerName': _sale['customerName'],
    };

    try {
      await retail.processReturn(data);
    } catch (e) {
      if (!mounted) return;
      setState(() => _processing = false);
      notify(context, 'Refund not recorded', subtitle: 'Check Sales history before trying again. $e', badge: 'FAILED', tone: IslandTone.warn);
      return;
    }

    // From here the refund exists. Never offer a retry.
    var creditNote = false;
    if (_method == 'credit') {
      try {
        await CreditRepository(widget.businessId).pay(
          (_sale['customerId'] ?? '').toString(), amount,
          method: 'refund', note: 'Refund on ${_sale['referenceId'] ?? _sale['id']}', byName: user?.fullName,
        );
      } catch (_) {
        creditNote = true;
      }
    }
    final failed = <String>[];
    for (final l in picked) {
      try {
        await retail.addInventory(l.productId, l.stockToRestore.round());
      } catch (_) {
        failed.add('${l.name} (+${l.stockToRestore.round()})');
      }
    }
    if (!mounted) return;
    if (creditNote) {
      notify(context, 'Refund recorded, debt not reduced', subtitle: 'Record ${formatNairaPrecise(amount)} as a payment in Credit', badge: 'CREDIT', tone: IslandTone.warn);
    } else if (failed.isEmpty) {
      notify(context, 'Refund recorded', subtitle: formatNairaPrecise(amount), badge: 'DONE');
    } else {
      notify(context, 'Refund recorded, stock not restored', subtitle: 'Add back by hand: ${failed.join(', ')}', badge: 'STOCK', tone: IslandTone.warn);
    }
    Navigator.of(context).pop(data);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final accent = profile.accent;
    final amount = _amount;
    final paid = paidAmount(_sale);
    final already = alreadyRefunded(_sale);
    final at = _sale['createdAt'] == null ? null : parseTimestamp(_sale['createdAt']);
    final ref = SaleSummary.fromMap(_sale, index: 0).title;

    return Scaffold(
      body: AmbientBackground(
        maxContentWidth: 720,
        accent: accent,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: _processing ? null : () => Navigator.of(context).maybePop()),
                Expanded(child: Text('Return or refund', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
              ]),
            ),
            Expanded(
              child: _loading
                  ? const Padding(padding: EdgeInsets.all(AppTokens.s16), child: SkeletonBlock(height: 220, radius: AppTokens.rCard))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16),
                      children: [
                        ManageCard(
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(ref, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink)),
                                if (at != null) Text(_when(at), style: AppType.sans(size: 12, color: t.inkMuted)),
                                if (already > 0) ...[
                                  const SizedBox(height: AppTokens.s8),
                                  StatusChip(label: 'Already refunded ${formatNairaPrecise(already)}', tone: StatusTone.warning),
                                ],
                              ]),
                            ),
                            Text(formatNairaPrecise(paid), style: AppType.mono(size: 18, weight: FontWeight.w700, color: t.ink)),
                          ]),
                        ),
                        const SizedBox(height: AppTokens.s16),
                        _heading(t, 'Items to return'),
                        if (_lines.isEmpty)
                          ManageCard(
                            child: Text(already > 0 ? 'Every item on this sale has already been returned.' : 'This sale has no items to return.',
                                style: AppType.sans(size: 14, color: t.inkMuted)),
                          )
                        else
                          for (final l in _lines)
                            Padding(
                              padding: const EdgeInsets.only(bottom: AppTokens.s8),
                              child: ManageCard(
                                child: Row(children: [
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                                      const SizedBox(height: 2),
                                      Text('${formatNairaPrecise(l.unitPrice)} each · up to ${l.remaining}', style: AppType.mono(size: 12, color: t.inkMuted)),
                                    ]),
                                  ),
                                  ManageStepper(
                                    value: l.selected,
                                    max: l.remaining,
                                    accent: accent,
                                    label: l.name,
                                    onChanged: _processing ? (_) {} : (v) => setState(() => l.selected = v),
                                  ),
                                ]),
                              ),
                            ),
                        const SizedBox(height: AppTokens.s16),
                        _heading(t, 'Reason'),
                        Wrap(spacing: 0, runSpacing: AppTokens.s8, children: [
                          for (final r in refundReasons) ManageChip(label: r, on: _reason == r, accent: accent, onTap: () => setState(() => _reason = r)),
                        ]),
                        if (_reason == 'Other') ...[
                          const SizedBox(height: AppTokens.s8),
                          ManageField(controller: _other, accent: accent, hint: 'Explain the reason', onChanged: (_) => setState(() {})),
                        ],
                        const SizedBox(height: AppTokens.s16),
                        _heading(t, 'Refund method'),
                        _Choice(title: 'Original payment method', hint: 'Back to how the customer paid', on: _method == 'original', accent: accent, onTap: () => setState(() => _method = 'original')),
                        _Choice(title: 'Cash', hint: 'Hand the money back now', on: _method == 'cash', accent: accent, onTap: () => setState(() => _method = 'cash')),
                        if ((_sale['customerId'] ?? '').toString().isNotEmpty)
                          _Choice(
                            title: 'Store credit',
                            hint: (_owed ?? 0) <= 0
                                ? 'Only for a customer who owes money. It reduces what they owe'
                                : (_owed! + 0.005 < amount ? 'Customer owes ${formatNairaPrecise(_owed!)}, less than this refund' : 'Takes ${formatNairaPrecise(amount)} off what the customer owes'),
                            on: _method == 'credit',
                            accent: accent,
                            onTap: (_owed ?? 0) > 0 && _owed! + 0.005 >= amount ? () => setState(() => _method = 'credit') : () {},
                          ),
                        const SizedBox(height: AppTokens.s8),
                        ManageCard(
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Keep out of daily sales totals', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
                                Text('Do not subtract this refund from daily revenue', style: AppType.sans(size: 12, color: t.inkMuted)),
                              ]),
                            ),
                            Switch.adaptive(value: _excludeFromTotals, activeColor: accent, onChanged: _processing ? null : (v) => setState(() => _excludeFromTotals = v)),
                          ]),
                        ),
                      ],
                    ),
            ),
            if (!_loading)
              Container(
                padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s12),
                decoration: BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.line))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text('Refund', style: AppType.sans(size: 12, color: t.inkMuted)),
                      OdometerText(value: amount, startFrom: amount, duration: const Duration(milliseconds: 380), format: formatNairaPrecise, style: AppType.mono(size: 20, weight: FontWeight.w700, color: t.ink)),
                    ]),
                  ),
                  const SizedBox(width: AppTokens.s12),
                  Expanded(
                    child: TactilePressable(
                      onTap: (_processing || _lines.isEmpty) ? null : _submit,
                      semanticLabel: 'Process refund',
                      child: Opacity(
                        opacity: (_processing || _lines.isEmpty) ? 0.6 : 1,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 52),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: t.danger, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                          child: Text(_processing ? 'Recording…' : 'Process refund', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _heading(AppTokens t, String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppTokens.s8),
        child: Semantics(header: true, child: Text(text, style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.inkMuted))),
      );

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String _when(DateTime d) {
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${_months[d.month - 1]} ${d.year} · $hh:$mm';
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.title, required this.hint, required this.on, required this.accent, required this.onTap});
  final String title, hint;
  final bool on;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: Semantics(
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: TactilePressable(
          onTap: onTap,
          semanticLabel: title,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16, vertical: AppTokens.s12),
            decoration: BoxDecoration(
              color: on ? AppTokens.tint(accent) : t.raised,
              borderRadius: BorderRadius.circular(AppTokens.rControl),
              border: Border.all(color: on ? accent : t.line, width: on ? 1.6 : 1),
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
                  Text(hint, style: AppType.sans(size: 12, color: t.inkMuted)),
                ]),
              ),
              if (on) Icon(Icons.check_circle_rounded, color: accent),
            ]),
          ),
        ),
      ),
    );
  }
}

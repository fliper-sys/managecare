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
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import 'badge_math.dart';

/// What a badge should hold and what it does: tank expected against actual
/// per product (with tank dips), payment methods, and bank deposits that can
/// be allocated to the selected badge.
class BadgeAccountabilityScreen extends StatefulWidget {
  const BadgeAccountabilityScreen({super.key});
  @override
  State<BadgeAccountabilityScreen> createState() => _State();
}

class _State extends State<BadgeAccountabilityScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = _data.isEmpty;
      _error = null;
    });
    try {
      final retail = context.read<RetailProvider>();
      final id = context.read<BusinessProvider>().currentBusiness?.id;
      if (id == null || id.isEmpty) throw StateError('No business selected');
      await retail.initialize(id);
      final r = await retail.loadPetroleumAccountability();
      if (!mounted) return;
      setState(() {
        _data = r['data'] is Map ? Map<String, dynamic>.from(r['data'] as Map) : r;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<double?> _askNumber({required String title, required String label, String initial = '', required String action}) {
    final ctl = TextEditingController(text: initial);
    return showManageSheet<double>(
      context,
      title: title,
      builder: (ctx) {
        final t = AppTokens.of(ctx);
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          ManageField(controller: ctl, accent: t.brand, label: label, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))], mono: true, autofocus: true),
          const SizedBox(height: AppTokens.s16),
          TactilePressable(
            onTap: () => Navigator.of(ctx).pop(badgeNumber(ctl.text)),
            semanticLabel: action,
            child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: t.brand, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text(action, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
          ),
        ]);
      },
    ).whenComplete(ctl.dispose);
  }

  Future<void> _allocate(Map<String, dynamic> row) async {
    final retail = context.read<RetailProvider>();
    final id = (row['id'] ?? '').toString();
    if (id.isEmpty || retail.selectedPetroleumBadgeId == null) return;
    final amount = await _askNumber(title: 'Allocate to badge ${retail.selectedPetroleumBadgeNumber ?? ''}', label: 'Deposit amount', action: 'Allocate');
    if (!validAllocation(amount) || !mounted) return;
    try {
      await retail.allocatePetroleumDeposit(depositId: id, amount: amount!);
      await _load();
      if (mounted) notify(context, 'Deposit allocation recorded', tone: IslandTone.ok);
    } catch (e) {
      if (mounted) notify(context, 'Could not allocate deposit', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _dip(ReconRow row) async {
    if (row.productId.isEmpty) return;
    final q = await _askNumber(title: 'Tank dip · ${row.name}', label: 'Actual physical quantity', initial: row.actualRaw, action: 'Save dip');
    if (!validDip(q) || !mounted) return;
    try {
      await context.read<RetailProvider>().submitPetroleumTankDip(productId: row.productId, actualQuantity: q!);
      await _load();
      if (mounted) notify(context, 'Tank dip recorded', subtitle: row.name, tone: IslandTone.ok);
    } catch (e) {
      if (mounted) notify(context, 'Could not record tank dip', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final retail = context.watch<RetailProvider>();
    final label = retail.selectedPetroleumBadgeNumber == null ? 'All badges' : 'Badge ${retail.selectedPetroleumBadgeNumber}';
    final a = accountability(_data);
    Widget heading(String s) => Padding(padding: const EdgeInsets.only(top: AppTokens.s16, bottom: AppTokens.s8), child: Text(s, style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.ink)));
    Widget none(String s) => Padding(padding: const EdgeInsets.symmetric(vertical: AppTokens.s8), child: Text(s, style: AppType.sans(size: 13, color: t.inkMuted)));
    return Scaffold(
      body: AmbientBackground(
        accent: t.brand,
        maxContentWidth: 720,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                Expanded(child: Text('$label accountability', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ManageIconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: _load),
              ]),
            ),
            Expanded(
              child: _loading
                  ? ListView(padding: const EdgeInsets.all(AppTokens.s16), children: const [SkeletonBlock(height: 72), SizedBox(height: AppTokens.s8), SkeletonBlock(height: 96), SizedBox(height: AppTokens.s8), SkeletonBlock(height: 96)])
                  : _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_error!, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
                          const SizedBox(height: AppTokens.s12),
                          ManageChip(label: 'Retry', icon: Icons.refresh_rounded, on: true, accent: t.brand, onTap: _load),
                        ])))
                      : RefreshIndicator(
                          onRefresh: _load,
                          color: t.brand,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s32),
                            children: [
                              ManageCard(
                                padding: const EdgeInsets.all(AppTokens.s16),
                                child: Row(children: [
                                  Icon(Icons.account_balance_wallet_outlined, color: t.inkMuted),
                                  const SizedBox(width: AppTokens.s12),
                                  Expanded(child: Text('Badge expected balance', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))),
                                  Text(formatNairaPrecise(a.expected), style: AppType.mono(size: 16, weight: FontWeight.w800, color: t.ink)),
                                ]),
                              ),
                              heading('Tank expected vs actual by product'),
                              if (a.products.isEmpty) none('No product reconciliation data returned'),
                              for (final raw in a.products) _recon(t, reconRow(raw)),
                              heading('Payment methods'),
                              if (a.payments.isEmpty) none('No payment summary returned'),
                              for (final raw in a.payments) _simple(t, Icons.payments_outlined, paymentRow(raw).method, '', formatNairaPrecise(paymentRow(raw).amount)),
                              heading('Bank deposits'),
                              if (a.deposits.isEmpty) none('No bank deposit summary returned'),
                              for (final raw in a.deposits) _deposit(t, raw, retail.selectedPetroleumBadgeId != null),
                            ],
                          ),
                        ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _recon(AppTokens t, ReconRow r) {
    final bad = r.variance.abs() > 0.005;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: ManageCard(
        padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s4, AppTokens.s12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.name, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
              const SizedBox(height: 2),
              Text('Expected ${r.expected.toStringAsFixed(2)} · Actual ${r.actual.toStringAsFixed(2)}', style: AppType.mono(size: 12, color: t.inkMuted)),
              Text('Variance ${r.variance.toStringAsFixed(2)}', style: AppType.mono(size: 12, weight: FontWeight.w700, color: bad ? (r.variance < 0 ? t.danger : t.warning) : t.success)),
            ]),
          ),
          ManageIconButton(tooltip: 'Record tank dip', icon: Icon(Icons.edit_note_rounded, color: t.ink), onPressed: () => _dip(r)),
        ]),
      ),
    );
  }

  Widget _simple(AppTokens t, IconData icon, String title, String sub, String trailing) => Padding(
        padding: const EdgeInsets.only(bottom: AppTokens.s8),
        child: ManageCard(
          padding: const EdgeInsets.all(AppTokens.s16),
          child: Row(children: [
            Icon(icon, size: 20, color: t.inkMuted),
            const SizedBox(width: AppTokens.s12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)), if (sub.isNotEmpty) Text(sub, style: AppType.sans(size: 12, color: t.inkMuted))])),
            Text(trailing, style: AppType.mono(size: 14, weight: FontWeight.w800, color: t.ink)),
          ]),
        ),
      );

  Widget _deposit(AppTokens t, Map<String, dynamic> raw, bool canAllocate) {
    final d = depositRow(raw);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: ManageCard(
        padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s4, AppTokens.s12),
        child: Row(children: [
          Icon(Icons.account_balance_outlined, size: 20, color: t.inkMuted),
          const SizedBox(width: AppTokens.s12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d.bank, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)), if (d.date.isNotEmpty) Text(d.date, style: AppType.sans(size: 12, color: t.inkMuted))])),
          Text(formatNairaPrecise(d.amount), style: AppType.mono(size: 14, weight: FontWeight.w800, color: t.ink)),
          if (canAllocate) ManageIconButton(tooltip: 'Allocate deposit to selected badge', icon: Icon(Icons.call_split_rounded, color: t.ink), onPressed: () => _allocate(raw)),
        ]),
      ),
    );
  }
}

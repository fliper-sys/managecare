import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/utils/worker_permissions.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../widgets/fuel_kit.dart';
import 'bank_deposit_math.dart';
import 'deposit_form_sheet.dart';

/// Bank deposits for a petroleum station: totals, history, and a sheet to
/// record a new deposit. Owners and managers only.
class FuelDepositsScreen extends StatelessWidget {
  const FuelDepositsScreen({super.key});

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
  List<DepositLine>? _lines;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool get _allowed {
    final u = context.read<AuthProvider>().currentUser;
    return canUseStationCash(role: WorkerPermissions.normalizeRole(u?.role ?? ''), isOwner: u?.isOwner == true);
  }

  Future<void> _load() async {
    if (!_allowed) {
      if (mounted) setState(() => _lines = const []);
      return;
    }
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/bank-deposits', query: {'limit': '100'});
      final rows = ((r['data'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (mounted) setState(() => _lines = [for (final x in rows) depositLine(x)]);
    } catch (e) {
      if (!mounted) return;
      setState(() => _lines ??= const []);
      notify(context, 'Failed to load deposits', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _record() async {
    final saved = await showDepositSheet(context, businessId: widget.businessId, accent: activeProfile(context).accent);
    if (saved != true || !mounted) return;
    notify(context, 'Bank deposit recorded', badge: 'SAVED');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    context.watch<AuthProvider>();
    final allowed = _allowed;
    final lines = _lines;

    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              const FuelHeader(title: 'Bank deposits'),
              Expanded(
                child: !allowed
                    ? const FuelMessage(title: 'Managers only', body: 'Only managers and admins can access bank deposits.')
                    : lines == null
                        ? const FuelListSkeleton()
                        : RefreshIndicator(
                            onRefresh: _load,
                            color: profile.accent,
                            child: ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                              itemCount: lines.length + 1,
                              itemBuilder: (context, i) {
                                if (i == 0) {
                                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                    Row(children: [
                                      Expanded(child: FuelStat(label: 'Deposited (shown)', value: formatNairaPrecise(depositsTotal(lines)))),
                                      const SizedBox(width: AppTokens.s8),
                                      Expanded(child: FuelStat(label: 'Cash at hand', value: lines.isEmpty ? '—' : formatNairaPrecise(lines.first.balance))),
                                    ]),
                                    const SizedBox(height: AppTokens.s12),
                                    TactilePressable(
                                      onTap: _record,
                                      semanticLabel: 'Record a bank deposit',
                                      child: Container(
                                        height: 52,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(color: profile.accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                                          Icon(Icons.add_rounded, color: t.onAccent),
                                          const SizedBox(width: AppTokens.s8),
                                          Text('Record deposit', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                                        ]),
                                      ),
                                    ),
                                    const SizedBox(height: AppTokens.s16),
                                    Semantics(header: true, child: Text('Deposit history', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink))),
                                    const SizedBox(height: AppTokens.s8),
                                    if (lines.isEmpty) const Padding(padding: EdgeInsets.only(top: AppTokens.s16), child: FuelMessage(title: 'No bank deposits yet', body: 'Recorded deposits will show here.')),
                                  ]);
                                }
                                final d = lines[i - 1];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                  child: StaggerIn(
                                    index: i < 8 ? i : 0,
                                    child: ManageCard(
                                      semanticLabel: '${formatNairaPrecise(d.amount)} deposited at ${d.bank}',
                                      padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, d.hasReceipt ? AppTokens.s4 : AppTokens.s16, AppTokens.s12),
                                      child: Row(children: [
                                        Icon(Icons.account_balance_outlined, color: t.inkMuted),
                                        const SizedBox(width: AppTokens.s12),
                                        Expanded(
                                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                            Text(formatNairaPrecise(d.amount), style: AppType.mono(size: 16, weight: FontWeight.w800, color: t.ink)),
                                            Text('${d.bank} · ${d.depositor}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 13, color: t.ink)),
                                            Text('${d.when} · Balance ${formatNairaPrecise(d.balance)}', style: AppType.sans(size: 12, color: t.inkMuted)),
                                          ]),
                                        ),
                                        if (d.hasReceipt)
                                          ManageIconButton(
                                            tooltip: 'Share receipt',
                                            icon: Icon(Icons.share_outlined, color: t.inkMuted),
                                            onPressed: () => Share.share(d.receiptUrl, subject: 'Bank deposit receipt'),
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

import 'package:flutter/material.dart';
import '../../../shared_features/active_profile.dart';
import 'package:provider/provider.dart';

import '../../../business_profiles/business_profiles.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/v2_route.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/sale_permissions.dart';
import 'credit_repository.dart';
import 'customer_ledger_screen.dart';

/// Credit tracker for owners and managers: who owes what, with a search and a
/// total. Reached from the POS menu. Cashiers see a short notice; they can
/// still sell on credit at the till.
class RetailCreditScreen extends StatelessWidget {
  const RetailCreditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const SizedBox.shrink();
    return TenantScope(tenantId: id, child: _CreditBody(businessId: id));
  }
}

class _CreditBody extends StatefulWidget {
  const _CreditBody({required this.businessId});
  final String businessId;
  @override
  State<_CreditBody> createState() => _CreditBodyState();
}

class _CreditBodyState extends State<_CreditBody> {
  late final CreditRepository _repo = CreditRepository(widget.businessId);
  List<DebtorRow> _rows = const [];
  Object? _error;
  bool _loading = true;
  String _query = '';
  bool _owingOnly = true;

  @override
  void initState() {
    super.initState();
    if (canManageCredit(context.read<AuthProvider>())) {
      _load();
    } else {
      _loading = false;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _repo.debtors();
      if (!mounted) return;
      setState(() {
        _rows = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _open(DebtorRow r) async {
    final changed = await Navigator.of(context).push<bool>(
      v2Route<bool>((_) => CustomerLedgerScreen(repo: _repo, customerId: r.id, name: r.name)),
    );
    if (changed == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final allowed = canManageCredit(context.read<AuthProvider>());
    final owing = _rows.where((r) => r.balance > 0.005).toList();
    final total = owing.fold<double>(0, (a, r) => a + r.balance);
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final r in (_owingOnly ? owing : _rows))
        if (q.isEmpty || r.name.toLowerCase().contains(q) || (r.phone ?? '').contains(q)) r,
    ];
    return Scaffold(
      body: AmbientBackground(
        maxContentWidth: 720,
        accent: accent,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                Expanded(child: Text('Credit', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                if (allowed) ManageIconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: _loading ? null : _load),
              ]),
            ),
            Expanded(
              child: !allowed
                  ? _note(t, 'Managers and owners only', 'Ask a manager to review credit accounts. You can still sell on credit to a customer who has room left.')
                  : _loading && _rows.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null && _rows.isEmpty
                          ? _note(t, 'Could not load credit', '$_error', action: ManageChip(label: 'Try again', on: true, accent: accent, onTap: _load))
                          : RefreshIndicator(
                              onRefresh: _load,
                              color: accent,
                              child: ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s24),
                                children: [
                                  ManageCard(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text('Owed to you', style: AppType.sans(size: 13, color: t.inkMuted)),
                                      OdometerText(value: total, format: formatNaira, style: AppType.mono(size: 32, weight: FontWeight.w700, color: t.ink)),
                                      Text('${owing.length} ${owing.length == 1 ? 'customer owes' : 'customers owe'}', style: AppType.sans(size: 13, color: t.inkMuted)),
                                    ]),
                                  ),
                                  const SizedBox(height: AppTokens.s12),
                                  ManageField(accent: accent, hint: 'Search customers', onChanged: (v) => setState(() => _query = v)),
                                  const SizedBox(height: AppTokens.s8),
                                  Wrap(spacing: AppTokens.s8, children: [
                                    ManageChip(label: 'Owing', on: _owingOnly, accent: accent, onTap: () => setState(() => _owingOnly = true)),
                                    ManageChip(label: 'All with credit', on: !_owingOnly, accent: accent, onTap: () => setState(() => _owingOnly = false)),
                                  ]),
                                  const SizedBox(height: AppTokens.s12),
                                  if (shown.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.all(AppTokens.s16),
                                      child: Text(
                                        _rows.isEmpty ? 'No credit yet. Set a limit on a customer to let them buy on credit.' : 'No customers match.',
                                        textAlign: TextAlign.center,
                                        style: AppType.sans(size: 14, color: t.inkMuted),
                                      ),
                                    ),
                                  for (var i = 0; i < shown.length; i++)
                                    StaggerIn(
                                      index: i,
                                      child: Padding(
                                        padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                        child: ManageCard(
                                          onTap: () => _open(shown[i]),
                                          semanticLabel: '${shown[i].name}, owes ${formatNairaPrecise(shown[i].balance)}',
                                          child: Row(children: [
                                            Expanded(
                                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                Text(shown[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                                                Text('Limit ${formatNaira(shown[i].limit)}', style: AppType.sans(size: 12, color: t.inkMuted)),
                                              ]),
                                            ),
                                            Text(formatNairaPrecise(shown[i].balance), style: AppType.mono(size: 15, weight: FontWeight.w700, color: shown[i].balance > 0 ? t.warning : t.inkMuted)),
                                            Icon(Icons.chevron_right_rounded, color: t.inkMuted),
                                          ]),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _note(AppTokens t, String title, String body, {Widget? action}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.s24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
            const SizedBox(height: AppTokens.s8),
            Text(body, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
            if (action != null) ...[const SizedBox(height: AppTokens.s12), action],
          ]),
        ),
      );
}

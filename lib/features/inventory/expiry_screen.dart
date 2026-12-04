import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/constants/routes.dart';
import '../../design/ambient_background.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/status_island.dart';
import '../../providers/business_provider.dart';
import '../../services/inventory_expiry_service.dart';
import '../../shared_features/active_profile.dart';
import '../../shared_features/session/tenant_scope.dart';
import 'expiry_math.dart';

/// Stock and procurement batches by expiry date: expired, today, 7 and 30
/// days, with search. Same service and rules as the old Expiry Tracker.
class ExpiryV2Screen extends StatelessWidget {
  const ExpiryV2Screen({super.key});
  @override
  Widget build(BuildContext context) {
    final b = context.select<BusinessProvider, ({String id, String name})?>((p) => p.currentBusiness == null ? null : (id: p.currentBusiness!.id, name: p.currentBusiness!.name));
    if (b == null || b.id.isEmpty) return const Scaffold(body: Center(child: Text('Please select a business first.')));
    return TenantScope(tenantId: b.id, child: _Body(businessId: b.id, businessName: b.name));
  }
}

class _Body extends StatefulWidget {
  const _Body({required this.businessId, required this.businessName});
  final String businessId, businessName;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _service = InventoryExpiryService();
  final _search = TextEditingController();
  List<InventoryExpiryAlert>? _alerts;
  String? _error;
  ExpiryFilter _filter = ExpiryFilter.all;
  String _query = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final a = await _service.fetchAlerts(widget.businessId);
      if (mounted) {
        setState(() {
          _alerts = a;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to load expiry tracking data: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final all = _alerts;
    final summary = _service.summarize(all ?? const []);
    final shown = all == null ? const <InventoryExpiryAlert>[] : filterExpiry(all, filter: _filter, query: _query);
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
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Expiry tracker', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink)),
                        Text(widget.businessName, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
                      ]),
                    ),
                    ManageIconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: _load),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s8),
                  child: Row(children: [
                    Expanded(child: _Tile(label: 'Expired', value: '${summary.expired}', color: t.danger)),
                    const SizedBox(width: AppTokens.s8),
                    Expanded(child: _Tile(label: 'Today', value: '${summary.dueToday}', color: t.warning)),
                    const SizedBox(width: AppTokens.s8),
                    Expanded(child: _Tile(label: 'Soon', value: '${summary.dueSoon}', color: t.info)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, 0, AppTokens.s16, AppTokens.s8),
                  child: ManageField(
                    controller: _search,
                    accent: accent,
                    hint: 'Search product, batch or category',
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
                    for (final (f, l) in const [(ExpiryFilter.all, 'All'), (ExpiryFilter.expired, 'Expired'), (ExpiryFilter.today, 'Today'), (ExpiryFilter.week, '7 days'), (ExpiryFilter.month, '30 days')])
                      ManageChip(label: l, on: _filter == f, accent: accent, onTap: () => setState(() => _filter = f)),
                  ]),
                ),
                Expanded(
                  child: all == null
                      ? (_error != null
                          ? _Notice(icon: Icons.error_outline_rounded, title: 'Unable to load expiry tracking', body: _error!, action: 'Retry', onAction: _load)
                          : ListView.builder(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(AppTokens.s16), itemCount: 4, itemBuilder: (_, __) => const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: SkeletonBlock(height: 110))))
                      : RefreshIndicator(
                          onRefresh: _load,
                          color: accent,
                          child: all.isEmpty
                              ? ListView(children: [_Notice(icon: Icons.verified_outlined, title: 'No expiring products found', body: 'Products and procurement batches with expiry dates will appear here once they are within the warning range.', action: 'Open inventory', onAction: () => Navigator.pushNamed(context, Routes.inventory))])
                              : shown.isEmpty
                                  ? ListView(children: [const _Notice(icon: Icons.filter_alt_off_rounded, title: 'No matches for this filter', body: 'Try a different search or filter.')])
                                  : ListView.builder(
                                      physics: const AlwaysScrollableScrollPhysics(),
                                      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s32),
                                      itemCount: shown.length,
                                      itemBuilder: (_, i) => Padding(padding: const EdgeInsets.only(bottom: AppTokens.s8), child: StaggerIn(index: i < 10 ? i : 0, child: _Card(alert: shown[i]))),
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

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value, required this.color});
  final String label, value;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ManageCard(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s12, horizontal: AppTokens.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: AppType.sans(size: 12, weight: FontWeight.w600, color: color)),
        Text(value, style: AppType.mono(size: 22, weight: FontWeight.w800, color: t.ink)),
      ]),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.title, required this.body, this.action, this.onAction});
  final IconData icon;
  final String title, body;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppTokens.s32),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 44, color: t.inkMuted),
        const SizedBox(height: AppTokens.s12),
        Text(title, textAlign: TextAlign.center, style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
        const SizedBox(height: AppTokens.s8),
        Text(body, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
        if (action != null && onAction != null) ...[
          const SizedBox(height: AppTokens.s16),
          ManageChip(label: action!, on: true, accent: activeProfile(context).accent, onTap: onAction!),
        ],
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.alert});
  final InventoryExpiryAlert alert;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final (color, tone) = switch (severityOf(alert)) {
      ExpirySeverity.expired => (t.danger, StatusTone.danger),
      ExpirySeverity.today => (t.warning, StatusTone.warning),
      ExpirySeverity.soon => (t.warning, StatusTone.warning),
      ExpirySeverity.ok => (t.success, StatusTone.success),
    };
    final fmt = DateFormat('dd MMM yyyy');
    Widget meta(String k, String v) => Padding(
          padding: const EdgeInsets.only(right: AppTokens.s16, top: AppTokens.s4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [Text('$k ', style: AppType.sans(size: 12, color: t.inkMuted)), Flexible(child: Text(v, style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.ink)))]),
        );
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(alert.isExpired ? Icons.warning_rounded : Icons.schedule_rounded, color: color, size: 22),
          const SizedBox(width: AppTokens.s12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(alert.productName, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
              const SizedBox(height: 2),
              Text(statusText(alert), style: AppType.sans(size: 12, color: t.inkMuted)),
            ]),
          ),
          const SizedBox(width: AppTokens.s8),
          StatusChip(label: badgeText(alert), tone: tone),
        ]),
        const SizedBox(height: AppTokens.s8),
        Wrap(children: [
          meta('Expiry', fmt.format(alert.expiryDate.toLocal())),
          meta('Quantity', quantityText(alert)),
          meta('Category', alert.category),
          meta('Source', sourceText(alert)),
        ]),
      ]),
    );
  }
}

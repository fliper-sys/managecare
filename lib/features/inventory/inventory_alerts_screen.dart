import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models/inventory_alert_model.dart';
import '../../design/ambient_background.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/notify.dart';
import '../../design/status_island.dart';
import '../../providers/inventory_alerts_provider.dart';
import '../../shared_features/active_profile.dart';
import 'inventory_alerts_math.dart';

/// Low-stock alerts on v2: summary, All / Critical / Warning, reorder and
/// acknowledge per alert. Same provider and actions as the old screen.
class InventoryAlertsV2Screen extends StatefulWidget {
  const InventoryAlertsV2Screen({super.key});
  @override
  State<InventoryAlertsV2Screen> createState() => _State();
}

class _State extends State<InventoryAlertsV2Screen> {
  AlertTab _tab = AlertTab.all;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<InventoryAlertsProvider>().loadAlerts();
    });
  }

  Future<void> _reorder(InventoryAlertsProvider p, InventoryAlert a) async {
    if (_busy.contains(a.id)) return;
    setState(() => _busy.add(a.id));
    try {
      await p.placeReorder(a.id, a);
      if (mounted) notify(context, 'Reorder placed', subtitle: '${a.productName} · ${a.reorderQuantity}', badge: 'STOCK', tone: IslandTone.ok);
    } catch (e) {
      if (mounted) notify(context, 'Could not place reorder', subtitle: '$e', tone: IslandTone.warn);
    } finally {
      if (mounted) setState(() => _busy.remove(a.id));
    }
  }

  Future<void> _ack(InventoryAlertsProvider p, InventoryAlert a) async {
    if (_busy.contains(a.id)) return;
    setState(() => _busy.add(a.id));
    try {
      await p.acknowledgeAlert(a.id);
      if (mounted) notify(context, 'Alert acknowledged', subtitle: a.productName, tone: IslandTone.info);
    } finally {
      if (mounted) setState(() => _busy.remove(a.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final p = context.watch<InventoryAlertsProvider>();
    final shown = [for (final a in p.activeAlerts) if (matchesTab(a.severity, _tab)) a];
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
                    Expanded(child: Text('Inventory alerts', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                    ManageIconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: p.loadAlerts),
                  ]),
                ),
                if (p.errorMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 0),
                    child: ManageCard(
                      padding: const EdgeInsets.all(AppTokens.s12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.errorMessage, style: AppType.sans(size: 13, color: t.danger)),
                        if (p.indexCreateUrl != null)
                          Padding(
                            padding: const EdgeInsets.only(top: AppTokens.s8),
                            child: ManageChip(
                              label: 'Create index in Firebase Console',
                              icon: Icons.open_in_new_rounded,
                              on: false,
                              accent: accent,
                              onTap: () async {
                                try {
                                  await launchUrl(Uri.parse(p.indexCreateUrl!), mode: LaunchMode.externalApplication);
                                } catch (_) {
                                  if (context.mounted) notify(context, 'Unable to open URL', tone: IslandTone.warn);
                                }
                              },
                            ),
                          ),
                      ]),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s8),
                  child: Row(children: [
                    Expanded(child: _Tile(label: 'Active', value: '${p.activeAlerts.length}', color: accent)),
                    const SizedBox(width: AppTokens.s8),
                    Expanded(child: _Tile(label: 'Critical', value: '${p.criticalCount}', color: t.danger)),
                    const SizedBox(width: AppTokens.s8),
                    Expanded(child: _Tile(label: 'Warning', value: '${p.warningCount}', color: t.warning)),
                  ]),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16), children: [
                    ManageChip(label: 'All', count: p.activeAlerts.length, on: _tab == AlertTab.all, accent: accent, onTap: () => setState(() => _tab = AlertTab.all)),
                    ManageChip(label: 'Critical', count: p.criticalCount, on: _tab == AlertTab.critical, accent: accent, onTap: () => setState(() => _tab = AlertTab.critical)),
                    ManageChip(label: 'Warning', count: p.warningCount, on: _tab == AlertTab.warning, accent: accent, onTap: () => setState(() => _tab = AlertTab.warning)),
                  ]),
                ),
                Expanded(
                  child: p.isLoading && p.activeAlerts.isEmpty
                      ? ListView.builder(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(AppTokens.s16), itemCount: 4, itemBuilder: (_, __) => const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: SkeletonBlock(height: 150)))
                      : RefreshIndicator(
                          onRefresh: p.loadAlerts,
                          color: accent,
                          child: shown.isEmpty
                              ? ListView(children: [
                                  Padding(
                                    padding: const EdgeInsets.all(AppTokens.s32),
                                    child: Column(children: [
                                      Icon(Icons.check_circle_outline_rounded, size: 48, color: t.success),
                                      const SizedBox(height: AppTokens.s12),
                                      Text(switch (_tab) { AlertTab.all => 'All inventory levels are healthy', AlertTab.critical => 'No critical alerts', AlertTab.warning => 'No warning alerts' }, textAlign: TextAlign.center, style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                                    ]),
                                  ),
                                ])
                              : ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s32),
                                  itemCount: shown.length,
                                  itemBuilder: (_, i) => Padding(
                                    padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                    child: StaggerIn(index: i < 10 ? i : 0, child: _AlertCard(alert: shown[i], busy: _busy.contains(shown[i].id), accent: accent, onReorder: () => _reorder(p, shown[i]), onAck: () => _ack(p, shown[i]))),
                                  ),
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
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s12, horizontal: AppTokens.s8),
      child: Column(children: [
        Text(value, style: AppType.mono(size: 22, weight: FontWeight.w800, color: color)),
        Text(label, style: AppType.sans(size: 12, color: t.inkMuted)),
      ]),
    );
  }
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({required this.alert, required this.busy, required this.accent, required this.onReorder, required this.onAck});
  final InventoryAlert alert;
  final bool busy;
  final Color accent;
  final VoidCallback onReorder, onAck;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final (color, icon, tone) = switch (alert.severity) {
      'critical' => (t.danger, Icons.warning_rounded, StatusTone.danger),
      'warning' => (t.warning, Icons.warning_amber_rounded, StatusTone.warning),
      _ => (t.info, Icons.info_outline_rounded, StatusTone.info),
    };
    final pct = stockPercent(alert.currentStock, alert.minimumThreshold);
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: AppTokens.s12),
          Expanded(child: Text(alert.productName, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink))),
          StatusChip(label: alert.severity.toUpperCase(), tone: tone),
        ]),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          _stat(t, 'In stock', '${alert.currentStock}'),
          _stat(t, 'Minimum', '${alert.minimumThreshold}'),
          _stat(t, 'Reorder', '${alert.reorderQuantity}'),
          _stat(t, 'Level', '${pct.toStringAsFixed(0)}%'),
        ]),
        const SizedBox(height: AppTokens.s12),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(minHeight: 6, value: stockFill(alert.currentStock, alert.minimumThreshold), backgroundColor: t.line, valueColor: AlwaysStoppedAnimation<Color>(color)),
        ),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          Expanded(
            child: TactilePressable(
              onTap: busy ? () {} : onReorder,
              semanticLabel: 'Reorder ${alert.productName}',
              child: Container(height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: busy ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.onAccent)) : Text('Reorder', style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.onAccent))),
            ),
          ),
          const SizedBox(width: AppTokens.s8),
          Expanded(
            child: TactilePressable(
              onTap: busy ? () {} : onAck,
              semanticLabel: 'Acknowledge ${alert.productName}',
              child: Container(height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)), child: Text('Acknowledge', style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.ink))),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _stat(AppTokens t, String l, String v) => Expanded(
        child: Column(children: [
          Text(l, style: AppType.sans(size: 11, color: t.inkMuted)),
          Text(v, style: AppType.mono(size: 15, weight: FontWeight.w800, color: t.ink)),
        ]),
      );
}

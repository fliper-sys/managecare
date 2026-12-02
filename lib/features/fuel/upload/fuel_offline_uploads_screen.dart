import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/industry_specific/gas/utils/pump_upload_offline_queue.dart';
import '../../../providers/business_provider.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/fuel_history_data.dart';
import '../widgets/fuel_kit.dart';
import 'fuel_upload_screen.dart';
import 'upload_math.dart';

/// Pump uploads saved on this device that have not reached a manager yet.
class FuelOfflineUploadsScreen extends StatelessWidget {
  const FuelOfflineUploadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: FuelMessage(title: 'No business selected'));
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
  List<Map<String, dynamic>>? _entries;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final e = await PumpUploadOfflineQueue.pendingEntries(widget.businessId);
    if (mounted) setState(() => _entries = e);
  }

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final n = await PumpUploadOfflineQueue.sync(widget.businessId);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      notify(context, n > 0 ? (n == 1 ? '1 upload synced' : '$n uploads synced') : 'Nothing could sync yet', subtitle: n > 0 ? null : 'Check the connection and try again.', badge: n > 0 ? 'SYNCED' : null, tone: n > 0 ? IslandTone.ok : IslandTone.info);
    } catch (e) {
      if (mounted) notify(context, 'Sync failed', subtitle: '$e', tone: IslandTone.warn);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _edit(Map<String, dynamic> entry) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FuelUploadScreen(prefillUpload: offlinePrefill(entry))));
    if (mounted) _load();
  }

  Future<void> _discard(OfflineUploadLine l) async {
    final ok = await showManageDialog<bool>(
      context,
      title: 'Discard this upload?',
      message: 'Pump ${l.pump} will not reach a manager. This cannot be undone.',
      accent: activeProfile(context).accent,
      actions: const [DialogAction('Keep', false), DialogAction('Discard', true, destructive: true)],
    );
    if (ok != true) return;
    await PumpUploadOfflineQueue.remove(widget.businessId, l.queuedId);
    if (!mounted) return;
    notify(context, 'Upload discarded');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final entries = _entries;
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(
                title: 'Offline uploads',
                subtitle: entries == null ? null : (entries.isEmpty ? 'All sent' : '${entries.length} waiting to sync'),
                trailing: [
                  ManageIconButton(
                    tooltip: 'Sync now',
                    icon: _syncing ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: t.ink)) : Icon(Icons.sync_rounded, color: t.ink),
                    onPressed: _syncing || (entries?.isEmpty ?? true) ? null : _syncNow,
                  ),
                ],
              ),
              Expanded(
                child: entries == null
                    ? const FuelListSkeleton()
                    : entries.isEmpty
                        ? const FuelMessage(title: 'No offline uploads', body: 'Uploads saved without a connection show here until they sync.')
                        : RefreshIndicator(
                            onRefresh: _load,
                            color: accent,
                            child: ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                              itemCount: entries.length,
                              itemBuilder: (_, i) {
                                final l = offlineLine(entries[i]);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                  child: TactilePressable(
                                    onTap: () => _edit(entries[i]),
                                    semanticLabel: 'Edit offline upload for pump ${l.pump}',
                                    child: ManageCard(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                        Row(children: [
                                          Expanded(child: Text('Pump ${l.pump}${l.product.isEmpty ? '' : ' · ${l.product}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
                                          StatusChip(
                                            label: l.photosMissing > 0 ? 'Photos missing' : (l.photosOnDevice > 0 ? 'Photos on device' : 'Ready to sync'),
                                            tone: l.photosMissing > 0 ? StatusTone.danger : (l.photosOnDevice > 0 ? StatusTone.warning : StatusTone.info),
                                          ),
                                        ]),
                                        const SizedBox(height: AppTokens.s4),
                                        Text('${l.opening.toStringAsFixed(3)} → ${l.closing.toStringAsFixed(3)} L · ${l.volume.toStringAsFixed(3)} L sold', style: AppType.mono(size: 12, color: t.inkMuted)),
                                        Text('Paid ${formatNairaPrecise(l.paid)}${l.queuedAt == null ? '' : ' · saved ${fuelStamp(l.queuedAt)}'}', style: AppType.sans(size: 12, color: t.inkMuted)),
                                        const SizedBox(height: AppTokens.s8),
                                        Row(children: [
                                          Icon(Icons.edit_outlined, size: 16, color: t.inkMuted),
                                          const SizedBox(width: AppTokens.s4),
                                          Text('Tap to edit', style: AppType.sans(size: 12, color: t.inkMuted)),
                                          const Spacer(),
                                          TactilePressable(
                                            onTap: () => _discard(l),
                                            semanticLabel: 'Discard upload for pump ${l.pump}',
                                            child: Padding(
                                              padding: const EdgeInsets.all(AppTokens.s8),
                                              child: Text('Discard', style: AppType.sans(size: 12, weight: FontWeight.w800, color: t.danger)),
                                            ),
                                          ),
                                        ]),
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

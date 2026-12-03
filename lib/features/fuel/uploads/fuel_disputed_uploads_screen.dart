import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/worker_permissions.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/fuel_history_data.dart';
import '../upload/upload_math.dart';
import '../widgets/fuel_kit.dart';
import 'dispute_math.dart';
import 'fuel_adjustment_history_screen.dart';

/// Uploads a manager marked as disputed: correct the figures, then resolve.
class FuelDisputedUploadsScreen extends StatelessWidget {
  const FuelDisputedUploadsScreen({super.key});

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
  List<Map<String, dynamic>>? _rows;
  bool _failed = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/uploads', query: {'isDisputed': 'true', 'limit': '200'});
      final rows = ((r['data'] as List?) ?? []).cast<Map<String, dynamic>>().map(pumpUploadRowToJson).toList();
      if (mounted) {
        setState(() {
          _rows = rows;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted && _rows == null) setState(() => _failed = true);
    }
  }

  Future<void> _review(Map<String, dynamic> row) async {
    final controllers = {
      for (final f in adjustFields) f.key: TextEditingController(text: (uploadNum(row[f.key]) ?? 0.0).toString()),
    };
    final note = TextEditingController();
    final accent = activeProfile(context).accent;
    try {
      final action = await showManageSheet<String>(
        context,
        title: 'Pump ${row['pumpNumber'] ?? ''} · ${row['productName'] ?? ''}',
        builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final f in adjustFields) ...[
            ManageField(
              controller: controllers[f.key],
              label: f.label,
              mono: true,
              accent: accent,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]'))],
            ),
            const SizedBox(height: AppTokens.s8),
          ],
          ManageField(controller: note, label: 'Resolution note (optional)', accent: accent),
          const SizedBox(height: AppTokens.s12),
          Row(children: [
            Expanded(child: _btn(ctx, 'Save adjustment', accent, filled: false, onTap: () => Navigator.of(ctx).pop('save'))),
            const SizedBox(width: AppTokens.s8),
            Expanded(child: _btn(ctx, 'Resolve & return', accent, filled: true, onTap: () => Navigator.of(ctx).pop('resolve'))),
          ]),
        ]),
      );
      if (action == null || !mounted) return;
      await _apply(row, {for (final e in controllers.entries) e.key: e.value.text}, note.text, action == 'resolve');
    } finally {
      for (final c in controllers.values) {
        c.dispose();
      }
      note.dispose();
    }
  }

  Widget _btn(BuildContext ctx, String label, Color accent, {required bool filled, required VoidCallback onTap}) {
    final t = AppTokens.of(ctx);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: filled ? accent : AppTokens.tint(accent, amount: 0.14), borderRadius: BorderRadius.circular(AppTokens.rControl)),
        child: Text(label, style: AppType.sans(size: 14, weight: FontWeight.w800, color: filled ? t.onAccent : accent)),
      ),
    );
  }

  Future<void> _apply(Map<String, dynamic> row, Map<String, String> typed, String note, bool resolve) async {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final auth = context.read<AuthProvider>().currentUser;
    final updates = adjustUpdates(row, typed);
    try {
      if (updates.isNotEmpty) {
        await ManagecareApiClient.instance.patch('/api/pumps/${widget.businessId}/uploads/$id/adjust', body: {
          'updates': updates,
          'note': note,
          'adjusted_by': auth?.id,
          'adjusted_by_name': auth?.fullName ?? auth?.email,
        });
      }
      if (resolve) {
        await ManagecareApiClient.instance.patch('/api/pumps/${widget.businessId}/uploads/$id/resolve', body: {
          'note': note,
          'resolved_by': auth?.id,
          'resolved_by_name': auth?.fullName ?? auth?.email,
        });
      }
      if (!mounted) return;
      notify(context, adjustResultMessage(resolve: resolve, changed: updates.isNotEmpty), tone: resolve || updates.isNotEmpty ? IslandTone.ok : IslandTone.info);
      _load();
    } catch (e) {
      if (mounted) notify(context, 'Failed to save review', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final user = context.watch<AuthProvider>().currentUser;
    final role = WorkerPermissions.normalizeRole(user?.role ?? '');
    final canManage = user?.isOwner == true || WorkerPermissions.canManagePumpDisputes(role);
    final rows = _rows;
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(
                title: 'Disputed uploads',
                trailing: [
                  ManageIconButton(
                    tooltip: 'Adjustment history',
                    icon: Icon(Icons.history, color: t.ink),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FuelAdjustmentHistoryScreen())),
                  ),
                ],
              ),
              Expanded(
                child: !canManage
                    ? const FuelMessage(title: 'You do not have access to this page')
                    : rows == null
                        ? (_failed ? FuelMessage(title: 'Could not load uploads', action: 'Try again', onAction: _load) : const FuelListSkeleton())
                        : rows.isEmpty
                            ? const FuelMessage(title: 'No disputed uploads')
                            : RefreshIndicator(
                                onRefresh: _load,
                                color: accent,
                                child: ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                                  itemCount: rows.length,
                                  itemBuilder: (_, i) {
                                    final r = rows[i];
                                    final up = DateTime.tryParse(r['uploadedAt']?.toString() ?? '')?.toLocal();
                                    final dis = DateTime.tryParse(r['disputedAt']?.toString() ?? '')?.toLocal();
                                    final reason = (r['disputeReason'] as String?) ?? '';
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                      child: ManageCard(
                                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                          Row(children: [
                                            Icon(Icons.flag, color: t.danger, size: 18),
                                            const SizedBox(width: AppTokens.s8),
                                            Expanded(child: Text('Pump ${r['pumpNumber'] ?? ''} · ${r['productName'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
                                          ]),
                                          const SizedBox(height: AppTokens.s4),
                                          if (up != null) Text('Uploaded ${fuelDay(up)} ${fuelStamp(up)}', style: AppType.sans(size: 12, color: t.inkMuted)),
                                          Text('Operator: ${r['workerName'] ?? 'N/A'}', style: AppType.sans(size: 12, color: t.inkMuted)),
                                          if (dis != null) Text('Disputed ${fuelDay(dis)} ${fuelStamp(dis)} by ${r['disputedByName'] ?? 'N/A'}', style: AppType.sans(size: 12, color: t.inkMuted)),
                                          if (reason.isNotEmpty) Text('Reason: $reason', style: AppType.sans(size: 12, color: t.ink)),
                                          const SizedBox(height: AppTokens.s8),
                                          Align(alignment: Alignment.centerRight, child: SizedBox(width: 140, child: _btn(context, 'Review', accent, filled: true, onTap: () => _review(r)))),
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
    );
  }
}

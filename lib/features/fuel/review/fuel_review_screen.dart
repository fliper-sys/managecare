import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/worker_permissions.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/fuel_history_data.dart';
import '../widgets/fuel_kit.dart';
import 'fuel_review_detail_screen.dart';
import 'upload_review_math.dart';

/// Pending pump uploads for a manager to approve, decline or mark faulty.
class FuelReviewScreen extends StatelessWidget {
  const FuelReviewScreen({super.key, this.initialUploadId});
  final String? initialUploadId;

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const Scaffold(body: FuelMessage(title: 'No business selected'));
    return TenantScope(tenantId: id, child: _Body(businessId: id, initialUploadId: initialUploadId));
  }
}

class _Body extends StatefulWidget {
  const _Body({required this.businessId, this.initialUploadId});
  final String businessId;
  final String? initialUploadId;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  List<Map<String, dynamic>>? _rows;
  Timer? _timer;
  String? _opened;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/uploads', query: {'status': 'pending_review', 'limit': '200', 'summary': 'true'});
      final rows = ((r['data'] as List?) ?? const []).cast<Map<String, dynamic>>().map(pumpUploadRowToJson).toList();
      if (!mounted) return;
      setState(() => _rows = rows);
      final target = widget.initialUploadId;
      if (target != null && target.isNotEmpty && _opened != target) {
        final row = rows.where((x) => '${x['id']}' == target).firstOrNull;
        if (row != null) {
          _opened = target;
          _review(row);
        }
      }
    } catch (_) {
      if (mounted && _rows == null) setState(() => _rows = const []);
    }
  }

  Future<void> _review(Map<String, dynamic> upload) async {
    var full = upload;
    try {
      final d = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/uploads/${upload['id']}');
      if (d is Map) full = pumpUploadRowToJson(Map<String, dynamic>.from(d));
    } catch (_) {
      // Older servers return the complete row in the list response.
    }
    if (!mounted) return;
    final decision = await Navigator.of(context).push<ReviewDecision>(MaterialPageRoute(builder: (_) => FuelReviewDetailScreen(businessId: widget.businessId, upload: full)));
    if (decision == null || !mounted) return;
    final auth = context.read<AuthProvider>().currentUser;
    try {
      if (decision.action == 'approve') {
        await ManagecareApiClient.instance.patch('/api/pumps/${widget.businessId}/uploads/${full['id']}/review', body: {
          'updates': approvalUpdates(values: decision.values, lines: decision.lines),
          'note': decision.note,
          'reviewed_by': auth?.id,
          'reviewed_by_name': auth?.fullName ?? auth?.email,
        });
      } else {
        await ManagecareApiClient.instance.patch('/api/pumps/${widget.businessId}/uploads/${full['id']}/decline', body: {
          'status': decision.action,
          'reason': decision.reason,
          'note': decision.note,
          'reviewed_by': auth?.id,
          'reviewed_by_name': auth?.fullName ?? auth?.email,
        });
      }
      if (!mounted) return;
      notify(context, reviewResultText(decision.action), badge: decision.action == 'approve' ? 'APPROVED' : 'MARKED', tone: decision.action == 'approve' ? IslandTone.ok : IslandTone.info);
      _load();
    } catch (e) {
      if (mounted) notify(context, 'Review failed', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final user = context.watch<AuthProvider>().currentUser;
    final role = WorkerPermissions.normalizeRole(user?.role ?? '');
    final canReview = user?.isOwner == true || WorkerPermissions.canManagePumpDisputes(role);
    final rows = _rows;

    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(title: 'Upload review', subtitle: rows == null || !canReview ? null : '${rows.length} waiting'),
              Expanded(
                child: !canReview
                    ? const FuelMessage(title: 'Managers only', body: 'Only managers can review pump uploads.')
                    : rows == null
                        ? const FuelListSkeleton()
                        : rows.isEmpty
                            ? const FuelMessage(title: 'All caught up', body: 'No pending pump uploads.')
                            : RefreshIndicator(
                                onRefresh: _load,
                                color: profile.accent,
                                child: ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                                  itemCount: rows.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: AppTokens.s8),
                                  itemBuilder: (context, i) {
                                    final u = rows[i];
                                    final at = fuelDate(u['submittedAt'] ?? u['uploadedAt']);
                                    return StaggerIn(
                                      index: i < 8 ? i : 0,
                                      child: ManageCard(
                                        onTap: () => _review(u),
                                        semanticLabel: 'Pump ${u['pumpNumber'] ?? ''}, ${u['workerName'] ?? 'N/A'}. Tap to review.',
                                        padding: const EdgeInsets.all(AppTokens.s16),
                                        child: Row(children: [
                                          Icon(Icons.pending_actions_outlined, color: profile.accent),
                                          const SizedBox(width: AppTokens.s12),
                                          Expanded(
                                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                              Text('Pump ${u['pumpNumber'] ?? ''} · ${u['productName'] ?? 'Fuel'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink)),
                                              Text([ '${u['workerName'] ?? 'N/A'}', if (at != null) fuelStamp(at.toLocal())].join(' · '), style: AppType.sans(size: 12, color: t.inkMuted)),
                                            ]),
                                          ),
                                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                            Text(formatNairaPrecise(reviewNum(u['totalPaid'])), style: AppType.mono(size: 15, weight: FontWeight.w700, color: t.ink)),
                                            Text('${reviewNum(u['soldVolume']).toStringAsFixed(3)} ${u['productUnit'] ?? 'L'}', style: AppType.mono(size: 12, color: t.inkMuted)),
                                          ]),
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

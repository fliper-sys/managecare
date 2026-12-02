import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart' show Routes;
import '../../../core/utils/worker_permissions.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/fuel_history_data.dart';
import '../widgets/fuel_kit.dart';
import 'upload_status_math.dart';

/// Pump upload status: what was approved, declined or is still waiting, with a
/// Reregister action for declined and faulty uploads.
class FuelUploadStatusScreen extends StatelessWidget {
  const FuelUploadStatusScreen({super.key});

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
  List<Map<String, dynamic>>? _rows;
  int _filter = 0;
  Timer? _timer;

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

  String get _role => WorkerPermissions.normalizeRole(context.read<AuthProvider>().currentUser?.role ?? '');

  Future<List<Map<String, dynamic>>> _byStatus(String status, String? workerId) async {
    final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/uploads', query: {
      'status': status,
      if (workerId != null && workerId.isNotEmpty) 'workerId': workerId,
      'limit': '100',
    });
    return ((r['data'] as List?) ?? const []).cast<Map<String, dynamic>>().map(pumpUploadRowToJson).toList();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final user = context.read<AuthProvider>().currentUser;
    final worker = _role == 'pump_operator' ? user?.id : null;
    try {
      // The four statuses load together instead of one after another.
      final parts = await Future.wait(uploadStatuses.map((s) => _byStatus(s, worker)));
      if (mounted) setState(() => _rows = sortUploadsNewestFirst(parts.expand((e) => e)));
    } catch (_) {
      if (mounted && _rows == null) setState(() => _rows = const []);
    }
  }

  Future<void> _reregister(Map<String, dynamic> upload) async {
    await Navigator.of(context).pushNamed(Routes.petroleumPumpUpload, arguments: {'prefillUpload': upload});
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final user = context.watch<AuthProvider>().currentUser;
    final role = WorkerPermissions.normalizeRole(user?.role ?? '');
    final allowed = canViewUploadStatus(role: role, isOwner: user?.isOwner == true);
    final rows = _rows;
    final counts = rows == null ? const <String, int>{} : uploadCounts(rows);
    final shown = rows == null ? const <Map<String, dynamic>>[] : filterUploads(rows, uploadFilters[_filter].$2);

    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              const FuelHeader(title: 'Upload status'),
              if (allowed && rows != null)
                FuelSegments(
                  labels: [
                    for (final f in uploadFilters) f.$2 == null ? 'All (${rows.length})' : '${f.$1} (${counts[f.$2] ?? 0})',
                  ],
                  index: _filter,
                  onChanged: (i) => setState(() => _filter = i),
                  accent: profile.accent,
                ),
              Expanded(
                child: !allowed
                    ? const FuelMessage(title: 'No access', body: 'Only pump operators and station managers can view upload status.')
                    : rows == null
                        ? const FuelListSkeleton()
                        : shown.isEmpty
                            ? const FuelMessage(title: 'No pump uploads found')
                            : RefreshIndicator(
                                onRefresh: _load,
                                color: profile.accent,
                                child: ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s4, AppTokens.s16, AppTokens.s32),
                                  itemCount: shown.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: AppTokens.s8),
                                  itemBuilder: (context, i) => StaggerIn(index: i < 8 ? i : 0, child: _Card(upload: shown[i], onReregister: _reregister)),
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

class _Card extends StatelessWidget {
  const _Card({required this.upload, required this.onReregister});
  final Map<String, dynamic> upload;
  final void Function(Map<String, dynamic>) onReregister;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final status = '${upload['status'] ?? 'declined'}';
    final reviewed = fuelDate(upload['reviewedAt']);
    final reason = '${upload['declineReason'] ?? ''}'.trim();
    final note = '${upload['reviewNote'] ?? ''}'.trim();
    final tone = switch (status) {
      'approved' => StatusTone.success,
      'pending_review' => StatusTone.warning,
      _ => StatusTone.danger,
    };
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      semanticLabel: 'Pump ${upload['pumpNumber'] ?? ''}, ${uploadStatusLabel(status)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Pump ${upload['pumpNumber'] ?? ''} · ${upload['productName'] ?? 'Fuel'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
          const SizedBox(width: AppTokens.s8),
          StatusChip(label: uploadStatusLabel(status), tone: tone),
        ]),
        if (reviewed != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text('Reviewed ${fuelStamp(reviewed.toLocal())}', style: AppType.sans(size: 12, color: t.inkMuted))),
        if (reason.isNotEmpty) Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text('Reason: $reason', style: AppType.sans(size: 13, color: t.ink))),
        if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Note: $note', style: AppType.sans(size: 13, color: t.inkMuted))),
        if (canReregisterUpload(status)) ...[
          const SizedBox(height: AppTokens.s12),
          TactilePressable(
            onTap: () => onReregister(upload),
            semanticLabel: 'Reregister this upload',
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppTokens.tint(t.brand), borderRadius: BorderRadius.circular(AppTokens.rControl)),
              child: Text('Reregister', style: AppType.sans(size: 14, weight: FontWeight.w800, color: AppTokens.deepen(t.brand))),
            ),
          ),
        ],
      ]),
    );
  }
}

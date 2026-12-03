import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart' show Routes;
import '../../../core/utils/worker_permissions.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/industry_specific/gas/screens/disputed_pump_uploads_screen.dart';
import '../../../presentation/industry_specific/gas/screens/petroleum_badge_context.dart';
import '../../../presentation/industry_specific/gas/utils/pump_config_cache.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../presentation/industry_specific/gas/utils/pump_upload_offline_queue.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/fuel_history_data.dart';
import '../upload/fuel_offline_uploads_screen.dart';
import '../upload/upload_math.dart';
import '../widgets/fuel_kit.dart';
import 'upload_history_math.dart';

/// Pump upload history on v2. Same reads, filters and actions as the old
/// `PumpUploadHistoryScreen`: review, mark disputed, owner delete.
class FuelUploadHistoryScreen extends StatelessWidget {
  const FuelUploadHistoryScreen({super.key});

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
  static const _poll = Duration(seconds: 15);

  List<Map<String, dynamic>>? _rows;
  List<Map<String, dynamic>> _pumps = const [];
  PumpOption? _pump;
  DateTimeRange? _range;
  bool _showMismatch = true;
  int _waiting = 0;
  String? _open;
  bool _failed = false;
  final Map<String, Map<String, dynamic>> _details = {};
  final Set<String> _loadingDetail = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final cached = await PumpConfigCache.load(widget.businessId);
      if (mounted && cached.isNotEmpty) setState(() => _pumps = cached);
      _loadPumps();
      _load();
      _count();
      _timer = Timer.periodic(_poll, (_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) _load();
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _mustPickPump {
    final role = WorkerPermissions.normalizeRole(context.read<AuthProvider>().currentUser?.role ?? '');
    return role == 'pump_operator';
  }

  Future<void> _count() async {
    final n = await PumpUploadOfflineQueue.pendingCount(widget.businessId);
    if (mounted && n != _waiting) setState(() => _waiting = n);
  }

  Future<void> _loadPumps() async {
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/pumps', query: {'isActive': 'true'});
      final rows = PumpConfigCache.sort(((r['data'] as List?) ?? []).cast<Map<String, dynamic>>().map(pumpRowToJson).toList());
      if (!mounted || rows.isEmpty) return;
      if (!PumpConfigCache.same(rows, _pumps)) {
        await PumpConfigCache.save(widget.businessId, rows);
        if (mounted) setState(() => _pumps = rows);
      }
    } catch (_) {
      // Keep the cached pumps.
    }
  }

  Future<void> _load() async {
    try {
      final q = <String, dynamic>{'limit': '200', 'isDisputed': 'false', 'summary': 'true'};
      if (_range != null) {
        q['from'] = DateTime(_range!.start.year, _range!.start.month, _range!.start.day).toIso8601String();
        q['to'] = DateTime(_range!.end.year, _range!.end.month, _range!.end.day, 23, 59, 59, 999).toIso8601String();
      }
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/uploads', query: q);
      final rows = ((r['data'] as List?) ?? []).cast<Map<String, dynamic>>().map(pumpUploadRowToJson).toList();
      if (mounted) {
        setState(() {
          _rows = rows;
          _failed = false;
        });
      }
    } catch (e) {
      // Keep the last good rows during a short outage.
      if (mounted && _rows == null) setState(() => _failed = true);
    }
  }

  Future<void> _loadDetail(String id) async {
    if (_details.containsKey(id) || !_loadingDetail.add(id)) return;
    setState(() {});
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/uploads/$id');
      if (r is Map && mounted) _details[id] = pumpUploadRowToJson(Map<String, dynamic>.from(r));
    } catch (_) {
      // The row stays usable without its photos.
    } finally {
      _loadingDetail.remove(id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(context: context, firstDate: DateTime(now.year - 5), lastDate: DateTime(now.year + 1), initialDateRange: _range);
    if (picked == null || !mounted) return;
    setState(() {
      _range = picked;
      _rows = null;
    });
    _load();
  }

  Future<void> _dispute(Map<String, dynamic> row) async {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final reason = TextEditingController();
    final accent = activeProfile(context).accent;
    final ok = await showManageDialog<bool>(
      context,
      title: 'Mark as disputed',
      message: 'This upload moves to Disputed uploads until it is resolved.',
      accent: accent,
      body: ManageField(controller: reason, label: 'Reason (optional)', accent: accent),
      actions: const [DialogAction('Cancel', false), DialogAction('Mark disputed', true, primary: true)],
    );
    final text = reason.text.trim();
    reason.dispose();
    if (ok != true || !mounted) return;
    final auth = context.read<AuthProvider>().currentUser;
    try {
      await ManagecareApiClient.instance.patch('/api/pumps/${widget.businessId}/uploads/$id/dispute', body: {
        'disputed_by': auth?.id,
        'disputed_by_name': auth?.fullName ?? auth?.email,
        if (text.isNotEmpty) 'dispute_reason': text,
      });
      if (!mounted) return;
      notify(context, 'Upload marked as disputed', badge: 'DONE');
      _load();
    } catch (e) {
      if (mounted) notify(context, 'Failed to mark as disputed', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    if (context.read<AuthProvider>().currentUser?.isOwner != true) {
      notify(context, 'Only the owner can delete uploads', tone: IslandTone.warn);
      return;
    }
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final ok = await showManageDialog<bool>(
      context,
      title: 'Delete this upload?',
      message: 'The pump upload record will be removed.',
      accent: activeProfile(context).accent,
      actions: const [DialogAction('Cancel', false), DialogAction('Delete', true, destructive: true)],
    );
    if (ok != true || !mounted) return;
    try {
      await ManagecareApiClient.instance.delete('/api/pumps/${widget.businessId}/uploads/$id');
      if (!mounted) return;
      notify(context, 'Pump upload deleted');
      _load();
    } catch (e) {
      if (mounted) notify(context, 'Failed to delete upload', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  void _viewPhoto(String url, String label) {
    Navigator.of(context).push<void>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) {
        final t = AppTokens.of(ctx);
        return Scaffold(
          backgroundColor: t.page,
          appBar: AppBar(title: Text(label), backgroundColor: t.page, foregroundColor: t.ink),
          body: Center(
            child: InteractiveViewer(
              maxScale: 5,
              child: Image.network(
                url,
                fit: BoxFit.contain,
                loadingBuilder: (_, child, p) => p == null ? child : const Center(child: CircularProgressIndicator()),
                errorBuilder: (_, __, ___) => Padding(padding: const EdgeInsets.all(AppTokens.s16), child: Text('Unable to load image', style: AppType.sans(size: 14, color: t.inkMuted))),
              ),
            ),
          ),
        );
      },
    ));
  }

  void _discrepancy(Map<String, dynamic> row) {
    final summary = (row['discrepancySummary'] as String?) ?? '';
    final rows = validationRows(row);
    showManageSheet<void>(
      context,
      title: 'Discrepancy details',
      builder: (ctx) {
        final t = AppTokens.of(ctx);
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (summary.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: AppTokens.s12), child: Text(summary, style: AppType.sans(size: 13, color: t.ink))),
          for (final v in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(v.label, style: AppType.sans(size: 12, color: t.inkMuted))),
                const SizedBox(width: AppTokens.s8),
                Text(
                  '${v.value >= 0 ? '+' : ''}${v.unit == 'L' ? '${v.value.toStringAsFixed(3)} L' : formatNairaPrecise(v.value)}',
                  style: AppType.mono(size: 13, weight: FontWeight.w700, color: v.value.abs() < 0.0005 ? t.ink : t.warning),
                ),
              ]),
            ),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final user = context.watch<AuthProvider>().currentUser;
    final role = WorkerPermissions.normalizeRole(user?.role ?? '');
    final isOwner = user?.isOwner == true;
    final canDispute = isOwner || WorkerPermissions.canManagePumpDisputes(role);
    final mustPick = role == 'pump_operator';
    final options = pumpOptions(pumps: _pumps, uploads: _rows ?? const []);
    final selected = options.any((o) => o.id == _pump?.id) ? _pump : null;
    final rows = _rows == null ? null : visibleUploads(_rows!, selected);

    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(
                title: 'Upload history',
                trailing: [
                  Badge(
                    isLabelVisible: _waiting > 0,
                    label: Text('$_waiting'),
                    child: ManageIconButton(
                      tooltip: 'Offline uploads',
                      icon: Icon(Icons.cloud_off_outlined, color: t.ink),
                      onPressed: () async {
                        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FuelOfflineUploadsScreen()));
                        _count();
                      },
                    ),
                  ),
                  if (canDispute)
                    ManageIconButton(
                      tooltip: 'Disputed uploads',
                      icon: Icon(Icons.flag_outlined, color: t.ink),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DisputedPumpUploadsScreen())),
                    ),
                ],
              ),
              const Padding(padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 0), child: PetroleumBadgeContextBar()),
              Padding(
                padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(
                    height: 40,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      if (!mustPick) ...[
                        ManageChip(label: 'All pumps', on: selected == null, accent: accent, onTap: () => setState(() => _pump = null)),
                        const SizedBox(width: AppTokens.s8),
                      ],
                      for (final o in options) ...[
                        ManageChip(label: o.label, on: selected?.id == o.id, accent: accent, onTap: () => setState(() => _pump = o)),
                        const SizedBox(width: AppTokens.s8),
                      ],
                    ]),
                  ),
                  const SizedBox(height: AppTokens.s8),
                  Row(children: [
                    ManageChip(
                      label: _range == null ? 'Any date' : '${fuelDay(_range!.start)} – ${fuelDay(_range!.end)}',
                      icon: Icons.calendar_today_outlined,
                      on: _range != null,
                      accent: accent,
                      onTap: _pickRange,
                    ),
                    if (_range != null)
                      ManageIconButton(
                        tooltip: 'Clear dates',
                        icon: Icon(Icons.close_rounded, color: t.inkMuted),
                        onPressed: () {
                          setState(() {
                            _range = null;
                            _rows = null;
                          });
                          _load();
                        },
                      ),
                    const Spacer(),
                    Text('Mismatch flags', style: AppType.sans(size: 12, color: t.inkMuted)),
                    Switch(value: _showMismatch, activeColor: accent, onChanged: (v) => setState(() => _showMismatch = v)),
                  ]),
                ]),
              ),
              Expanded(
                child: mustPick && selected == null
                    ? const FuelMessage(title: 'Select one pump', body: 'Choose a pump above to see its uploads.')
                    : rows == null
                        ? (_failed ? FuelMessage(title: 'Could not load uploads', action: 'Try again', onAction: _load) : const FuelListSkeleton())
                        : rows.isEmpty
                            ? const FuelMessage(title: 'No pump uploads yet', body: 'Uploads show here once they are submitted.')
                            : RefreshIndicator(
                                onRefresh: _load,
                                color: accent,
                                child: ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, 0, AppTokens.s16, AppTokens.s32),
                                  itemCount: rows.length,
                                  itemBuilder: (_, i) => Padding(
                                    padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                    child: _card(t, accent, rows[i], canDispute: canDispute, isOwner: isOwner),
                                  ),
                                ),
                              ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _card(AppTokens t, Color accent, Map<String, dynamic> r, {required bool canDispute, required bool isOwner}) {
    final id = r['id']?.toString() ?? '';
    final open = _open == id && id.isNotEmpty;
    final status = r['status']?.toString() ?? 'approved';
    final sold = historySoldVolume(r);
    final expected = historyExpected(r, sold);
    final when = DateTime.tryParse(r['uploadedAt']?.toString() ?? '')?.toLocal();
    final mismatch = _showMismatch && hasMismatch(r);
    final tone = switch (historyStatusTone(status)) {
      'success' => StatusTone.success,
      'danger' => StatusTone.danger,
      _ => StatusTone.warning,
    };
    final detail = _details[id] ?? r;
    final notes = (r['discrepancyNotes'] as List?)?.whereType<String>().toList() ?? const <String>[];
    final summary = (r['discrepancySummary'] as String?) ?? '';
    final badges = context.read<RetailProvider>().petroleumBadges;
    final badgeText = petroleumBadgeAllocationSummary(badges, r['badgeAllocations'] ?? r['badge_allocations']);
    final breakdown = historyBreakdown(r['cashBreakdown']);
    final cash = historyCash(r);
    final pos = uploadNum(r['posAmount']) ?? 0;
    final paid = historyTotalPaid(r);
    final reason = r['declineReason']?.toString().trim() ?? '';
    final note = r['reviewNote']?.toString().trim() ?? '';

    final photos = <(String, String?)>[
      ('Shift opening cash', detail['shiftOpeningCashPhotoUrl'] as String?),
      ('Shift close cash', detail['shiftCloseCashPhotoUrl'] as String?),
      ('Opening image', detail['openingPhotoUrl'] as String?),
      ('Closing image', detail['closingPhotoUrl'] as String?),
    ];

    return ManageCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TactilePressable(
          onTap: () {
            setState(() => _open = open ? null : id);
            if (!open && id.isNotEmpty) _loadDetail(id);
          },
          semanticLabel: 'Pump ${r['pumpNumber'] ?? ''} upload, ${open ? 'collapse' : 'expand'}',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('Pump ${r['pumpNumber'] ?? ''} · ${r['productName'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
              if (mismatch) const Padding(padding: EdgeInsets.only(right: AppTokens.s4), child: StatusChip(label: 'Mismatch', tone: StatusTone.warning)),
              if (r['hasEdits'] == true) Padding(padding: const EdgeInsets.only(right: AppTokens.s4), child: Icon(Icons.edit_note_outlined, size: 18, color: t.inkMuted, semanticLabel: 'Edited during manager review')),
              StatusChip(label: historyStatusLabel(status), tone: tone),
            ]),
            const SizedBox(height: AppTokens.s4),
            Text('${when == null ? '' : '${fuelDay(when)} ${fuelStamp(when)} · '}${r['workerName'] ?? 'N/A'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
            if (badgeText.isNotEmpty) Text('Stock badge: $badgeText', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
            const SizedBox(height: AppTokens.s8),
            Row(children: [
              Expanded(child: FuelStat(label: 'Sold', value: '${sold.toStringAsFixed(3)} L')),
              const SizedBox(width: AppTokens.s8),
              Expanded(child: FuelStat(label: 'Expected', value: formatNairaPrecise(expected))),
            ]),
          ]),
        ),
        if (open) ...[
          const SizedBox(height: AppTokens.s12),
          if (_loadingDetail.contains(id)) const Padding(padding: EdgeInsets.only(bottom: AppTokens.s8), child: LinearProgressIndicator()),
          _kv(t, 'Meter', '${uploadText('${r['openingVolume']}').toStringAsFixed(3)} → ${uploadText('${r['closingVolume']}').toStringAsFixed(3)} L'),
          _kv(t, 'Analog', '${uploadText('${r['analogOpeningVolume']}').toStringAsFixed(3)} → ${uploadText('${r['analogClosingVolume']}').toStringAsFixed(3)} L'),
          if (r['shiftOpeningCash'] != null) _kv(t, 'Shift opening cash', formatNairaPrecise(uploadText('${r['shiftOpeningCash']}'))),
          if (r['shiftCloseCash'] != null) _kv(t, 'Shift close cash', formatNairaPrecise(uploadText('${r['shiftCloseCash']}'))),
          if (breakdown.isNotEmpty) _kv(t, 'Cash breakdown', breakdown),
          if (cash > 0) _kv(t, 'Pump cash', formatNairaPrecise(cash)),
          if (pos > 0) _kv(t, 'POS', formatNairaPrecise(pos)),
          if (paid > 0) _kv(t, 'Total paid', formatNairaPrecise(paid)),
          if ((r['saleId']?.toString() ?? '').isNotEmpty) _kv(t, 'Sale id', '${r['saleId']}'),
          if (reason.isNotEmpty) _kv(t, 'Decline reason', reason),
          if (note.isNotEmpty) _kv(t, 'Manager note', note),
          if (summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppTokens.s8),
              child: TactilePressable(
                onTap: () => _discrepancy(r),
                semanticLabel: 'Open discrepancy details',
                child: Container(
                  padding: const EdgeInsets.all(AppTokens.s12),
                  decoration: BoxDecoration(color: AppTokens.tint(t.warning, amount: 0.12), borderRadius: BorderRadius.circular(AppTokens.rRow)),
                  child: Row(children: [
                    Icon(Icons.info_outline, size: 18, color: t.warning),
                    const SizedBox(width: AppTokens.s8),
                    Expanded(child: Text(summary, style: AppType.sans(size: 12, color: t.ink))),
                    Icon(Icons.chevron_right, size: 18, color: t.inkMuted),
                  ]),
                ),
              ),
            ),
          if (notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppTokens.s8),
              child: Wrap(spacing: AppTokens.s4, runSpacing: AppTokens.s4, children: [for (final n in notes) StatusChip(label: n)]),
            ),
          if (photos.any((p) => p.$2 != null && p.$2!.isNotEmpty)) ...[
            const SizedBox(height: AppTokens.s12),
            LayoutBuilder(builder: (context, c) {
              final w = (c.maxWidth - AppTokens.s8) / 2;
              return Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
                for (final p in photos)
                  if (p.$2 != null && p.$2!.isNotEmpty)
                    SizedBox(
                      width: w,
                      child: TactilePressable(
                        onTap: () => _viewPhoto(p.$2!, p.$1),
                        semanticLabel: 'View ${p.$1} photo',
                        child: Container(
                          height: 110,
                          decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rRow), border: Border.all(color: t.line)),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(fit: StackFit.expand, children: [
                            Image.network(p.$2!, fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, __, ___) => Icon(Icons.image_not_supported_outlined, color: t.inkMuted)),
                            Align(
                              alignment: Alignment.bottomLeft,
                              child: Container(width: double.infinity, color: t.surface, padding: const EdgeInsets.symmetric(horizontal: AppTokens.s8, vertical: AppTokens.s4), child: Text(p.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 11, weight: FontWeight.w700, color: t.ink))),
                            ),
                          ]),
                        ),
                      ),
                    ),
              ]);
            }),
          ],
          const SizedBox(height: AppTokens.s12),
          Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s4, children: [
            if (status == 'pending_review')
              _action(t, accent, Icons.fact_check_outlined, 'Review', () => Navigator.pushNamed(context, Routes.petroleumPumpUploadReview, arguments: {'uploadId': r['id']})),
            if (canDispute) _action(t, t.warning, Icons.flag_outlined, 'Mark disputed', () => _dispute(r)),
            if (isOwner) _action(t, t.danger, Icons.delete_outline, 'Delete', () => _delete(r)),
          ]),
        ],
      ]),
    );
  }

  Widget _kv(AppTokens t, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(k, style: AppType.sans(size: 12, color: t.inkMuted))),
          const SizedBox(width: AppTokens.s8),
          Flexible(child: Text(v, textAlign: TextAlign.end, style: AppType.mono(size: 12, weight: FontWeight.w600, color: t.ink))),
        ]),
      );

  Widget _action(AppTokens t, Color color, IconData icon, String label, VoidCallback onTap) => TactilePressable(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
          decoration: BoxDecoration(color: AppTokens.tint(color, amount: 0.14), borderRadius: BorderRadius.circular(AppTokens.rControl)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: AppTokens.s4),
            Text(label, style: AppType.sans(size: 13, weight: FontWeight.w800, color: color)),
          ]),
        ),
      );
}

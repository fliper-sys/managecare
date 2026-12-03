import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/amount_formatter.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../providers/business_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../history/fuel_history_data.dart';
import '../widgets/fuel_kit.dart';
import 'dispute_math.dart';

/// Audit trail of disputes and adjustments to pump uploads.
class FuelAdjustmentHistoryScreen extends StatelessWidget {
  const FuelAdjustmentHistoryScreen({super.key});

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
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/upload-adjustments', query: {'limit': '200'});
      final rows = ((r['data'] as List?) ?? []).cast<Map<String, dynamic>>().map(pumpUploadAdjustmentRowToJson).toList();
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

  String _value(Object? v) => v is num ? formatAmount(v.toDouble(), decimalDigits: 2) : (v?.toString() ?? '');

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final rows = _rows;
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              const FuelHeader(title: 'Adjustment history', subtitle: 'Disputes and corrections'),
              Expanded(
                child: rows == null
                    ? (_failed ? FuelMessage(title: 'Could not load history', action: 'Try again', onAction: _load) : const FuelListSkeleton())
                    : rows.isEmpty
                        ? const FuelMessage(title: 'No adjustments recorded yet')
                        : RefreshIndicator(
                            onRefresh: _load,
                            color: accent,
                            child: ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                              itemCount: rows.length,
                              itemBuilder: (_, i) {
                                final r = rows[i];
                                final at = DateTime.tryParse(r['adjustedAt']?.toString() ?? '')?.toLocal();
                                final changes = (r['changes'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const <Map<String, dynamic>>[];
                                final note = (r['note'] as String?) ?? '';
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                  child: ManageCard(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                      Text('Pump ${r['pumpNumber'] ?? ''} · ${r['productName'] ?? ''}', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink)),
                                      const SizedBox(height: AppTokens.s4),
                                      Text(adjustActionLabel((r['action'] as String?) ?? ''), style: AppType.sans(size: 13, weight: FontWeight.w700, color: accent)),
                                      if (at != null) Text('By ${r['adjustedByName'] ?? 'N/A'} · ${fuelDay(at)} ${fuelStamp(at)}', style: AppType.sans(size: 12, color: t.inkMuted)),
                                      if (changes.isNotEmpty) const SizedBox(height: AppTokens.s8),
                                      for (final c in changes)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 2),
                                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                            Expanded(child: Text(adjustFieldLabel(c['field']?.toString() ?? ''), style: AppType.sans(size: 12, color: t.inkMuted))),
                                            const SizedBox(width: AppTokens.s8),
                                            Flexible(child: Text('${_value(c['oldValue'])} → ${_value(c['newValue'])}', textAlign: TextAlign.end, style: AppType.mono(size: 12, weight: FontWeight.w600, color: t.ink))),
                                          ]),
                                        ),
                                      if (note.isNotEmpty) ...[
                                        const SizedBox(height: AppTokens.s8),
                                        Text('Note: $note', style: AppType.sans(size: 12, color: t.inkMuted)),
                                      ],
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

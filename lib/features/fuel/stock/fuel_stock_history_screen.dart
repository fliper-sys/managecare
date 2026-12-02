import 'package:flutter/material.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../history/fuel_history_data.dart';
import '../widgets/fuel_kit.dart';
import 'fuel_stock_math.dart';

/// Every fuel stock change, newest first.
class FuelStockHistoryScreen extends StatefulWidget {
  const FuelStockHistoryScreen({super.key, required this.businessId});
  final String businessId;
  @override
  State<FuelStockHistoryScreen> createState() => _FuelStockHistoryScreenState();
}

class _FuelStockHistoryScreenState extends State<FuelStockHistoryScreen> {
  List<Map<String, dynamic>>? _rows;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final r = await ManagecareApiClient.instance.get('/api/inventory/${widget.businessId}/fuel-stock-history', query: {'limit': '200'});
      final rows = [
        for (final m in ((r['data'] as List?) ?? const []).whereType<Map>()) _merge(Map<String, dynamic>.from(m))
      ];
      if (mounted) setState(() => _rows = rows);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Fields stored under `metadata` read as if they were top level.
  Map<String, dynamic> _merge(Map<String, dynamic> row) {
    final meta = row['metadata'];
    if (meta is Map) {
      for (final e in meta.entries) {
        row.putIfAbsent(e.key.toString(), () => e.value);
      }
    }
    return row;
  }

  @override
  Widget build(BuildContext context) {
    final profile = activeProfile(context);
    final rows = _rows;
    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              const FuelHeader(title: 'Fuel stock history'),
              Expanded(
                child: _failed && rows == null
                    ? FuelMessage(title: 'History could not be loaded', action: 'Try again', onAction: _load)
                    : rows == null
                        ? const FuelListSkeleton()
                        : rows.isEmpty
                            ? const FuelMessage(title: 'No stock changes yet', body: 'Adding or updating fuel stock will show here.')
                            : RefreshIndicator(
                                onRefresh: _load,
                                color: profile.accent,
                                child: ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                                  itemCount: rows.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: AppTokens.s8),
                                  itemBuilder: (context, i) => _Entry(row: rows[i]),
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

class _Entry extends StatelessWidget {
  const _Entry({required this.row});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final change = fuelNum(row['quantity_change']);
    final unit = '${row['unit'] ?? ''}';
    final by = '${row['performed_by_name'] ?? row['performed_by_id'] ?? ''}';
    final when = fuelStamp(fuelDate(row['created_at'])?.toLocal());
    final action = fuelActionLabel('${row['action'] ?? row['change_type'] ?? ''}');
    final up = change >= 0;
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      semanticLabel: '${row['product_name'] ?? 'Fuel'}, $action, ${signedQty(change)} $unit',
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${row['product_name'] ?? 'Fuel'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink)),
            Text([action, when, if (by.isNotEmpty) by].where((e) => e.isNotEmpty).join(' · '), style: AppType.sans(size: 12, color: t.inkMuted)),
            const SizedBox(height: AppTokens.s8),
            Text('Stock ${fuelNum(row['previous_stock']).toStringAsFixed(2)} → ${fuelNum(row['next_stock']).toStringAsFixed(2)} $unit', style: AppType.mono(size: 12, color: t.inkMuted)),
            Text('Price ${formatNairaPrecise(fuelNum(row['previous_price']))} → ${formatNairaPrecise(fuelNum(row['next_price']))}', style: AppType.mono(size: 12, color: t.inkMuted)),
          ]),
        ),
        const SizedBox(width: AppTokens.s8),
        Text(signedQty(change), style: AppType.mono(size: 16, weight: FontWeight.w800, color: up ? t.success : t.warning)),
      ]),
    );
  }
}

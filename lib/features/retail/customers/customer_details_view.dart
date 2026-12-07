import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import 'customer_details_math.dart';

/// The v2 customer details screen body. The old screen keeps loading, editing,
/// deleting and starting a sale; this draws it and reports taps. A null
/// [onEdit], [onDelete] or [onSale] hides that action (access rules).
class CustomerDetailsView extends StatelessWidget {
  const CustomerDetailsView({
    super.key,
    required this.accent,
    required this.loading,
    required this.error,
    required this.customer,
    required this.history,
    required this.historyLoading,
    required this.onBack,
    required this.onRefresh,
    this.onEdit,
    this.onDelete,
    this.onSale,
  });

  final Color accent;
  final bool loading;
  final String? error;
  final Map<String, dynamic> customer;
  final List<Map<String, dynamic>> history;
  final bool historyLoading;
  final VoidCallback onBack;
  final Future<void> Function() onRefresh;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onSale;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        maxContentWidth: 720,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: onBack),
                Expanded(child: Text('Customer', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                if (onEdit != null && error == null && !loading) ManageIconButton(tooltip: 'Edit customer', icon: Icon(Icons.edit_outlined, color: t.ink), onPressed: onEdit!),
                if (onDelete != null && error == null && !loading) ManageIconButton(tooltip: 'Delete customer', icon: Icon(Icons.delete_outline_rounded, color: t.danger), onPressed: onDelete!),
              ]),
            ),
            Expanded(child: _body(context, t)),
          ]),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, AppTokens t) {
    if (loading) {
      return ListView(padding: const EdgeInsets.all(AppTokens.s16), children: const [
        SkeletonBlock(height: 96),
        SizedBox(height: AppTokens.s12),
        SkeletonBlock(height: 140),
        SizedBox(height: AppTokens.s12),
        SkeletonBlock(height: 96),
      ]);
    }
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.s24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.person_off_outlined, size: 40, color: t.inkFaint),
            const SizedBox(height: AppTokens.s12),
            Text(error!, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
            const SizedBox(height: AppTokens.s16),
            TextButton(onPressed: onRefresh, child: Text('Try again', style: AppType.sans(size: 14, weight: FontWeight.w800, color: accent))),
          ]),
        ),
      );
    }
    final name = detailName(customer);
    final active = isActiveCustomer(customer);
    final lines = sortedPurchases(history);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s32),
        children: [
          StaggerIn(
            index: 0,
            child: ManageCard(
              padding: const EdgeInsets.all(AppTokens.s16),
              child: Row(children: [
                CircleAvatar(radius: 28, backgroundColor: AppTokens.tint(accent, amount: 0.18), child: Text(initialsOf(name), style: AppType.sans(size: 18, weight: FontWeight.w800, color: accent))),
                const SizedBox(width: AppTokens.s16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 18, weight: FontWeight.w800, color: t.ink)),
                    const SizedBox(height: 2),
                    Text('Customer since ${dayLabel(toDate(customer['createdAt']))}', style: AppType.sans(size: 12, color: t.inkMuted)),
                  ]),
                ),
                StatusChip(label: active ? 'Active' : 'Inactive', tone: active ? StatusTone.success : StatusTone.neutral),
              ]),
            ),
          ),
          const SizedBox(height: AppTokens.s12),
          StaggerIn(
            index: 1,
            child: Row(children: [
              Expanded(child: _Stat(label: 'Orders', value: '${orderCount(customer)}', icon: Icons.shopping_bag_outlined, accent: accent)),
              const SizedBox(width: AppTokens.s8),
              Expanded(child: _Stat(label: 'Total spent', value: formatNaira(totalSpent(customer)), icon: Icons.trending_up_rounded, accent: accent)),
              const SizedBox(width: AppTokens.s8),
              Expanded(child: _Stat(label: 'Points', value: '${loyaltyPoints(customer)}', icon: Icons.stars_rounded, accent: accent)),
            ]),
          ),
          if (onSale != null) ...[
            const SizedBox(height: AppTokens.s12),
            StaggerIn(
              index: 2,
              child: TactilePressable(
                onTap: onSale,
                semanticLabel: 'Start a sale for $name',
                child: Container(
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.point_of_sale, size: 18, color: t.onBrand),
                    const SizedBox(width: AppTokens.s8),
                    Text('Start a sale', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onBrand)),
                  ]),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppTokens.s16),
          StaggerIn(
            index: 3,
            child: ManageCard(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16, vertical: AppTokens.s8),
              child: Column(children: [
                _Contact(icon: Icons.phone_outlined, label: 'Phone', value: detailValue(customer['phoneNumber'] ?? customer['phone'])),
                _Contact(icon: Icons.email_outlined, label: 'Email', value: detailValue(customer['email'])),
                _Contact(icon: Icons.location_on_outlined, label: 'Address', value: detailValue(customer['address'])),
              ]),
            ),
          ),
          const SizedBox(height: AppTokens.s16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              Expanded(child: Text('Purchase history', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink))),
              if (lines.isNotEmpty) Text('avg ${formatNaira(averageSale(lines))}', style: AppType.sans(size: 11, color: t.inkFaint)),
            ]),
          ),
          const SizedBox(height: AppTokens.s8),
          if (historyLoading)
            const SkeletonBlock(height: 72)
          else if (lines.isEmpty)
            ManageCard(child: Padding(padding: const EdgeInsets.all(AppTokens.s8), child: Text('No purchases yet for this customer.', style: AppType.sans(size: 13, color: t.inkMuted))))
          else
            for (final l in lines) ...[
              _Purchase(line: l, accent: accent),
              const SizedBox(height: AppTokens.s8),
            ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.icon, required this.accent});
  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: accent),
        const SizedBox(height: AppTokens.s8),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: AppType.mono(size: 16, weight: FontWeight.w800, color: t.ink))),
        Text(label, style: AppType.sans(size: 11, color: t.inkMuted)),
      ]),
    );
  }
}

class _Contact extends StatelessWidget {
  const _Contact({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final missing = value == 'N/A';
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.rControl),
      onTap: missing
          ? null
          : () async {
              await Clipboard.setData(ClipboardData(text: value));
              if (context.mounted) notify(context, '$label copied', subtitle: value, tone: IslandTone.ok);
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.s12),
        child: Row(children: [
          Icon(icon, size: 20, color: t.inkMuted),
          const SizedBox(width: AppTokens.s12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: AppType.sans(size: 11, color: t.inkFaint)),
              Text(value, style: AppType.sans(size: 14, weight: FontWeight.w600, color: missing ? t.inkFaint : t.ink)),
            ]),
          ),
          if (!missing) Icon(Icons.copy_rounded, size: 16, color: t.inkFaint),
        ]),
      ),
    );
  }
}

class _Purchase extends StatelessWidget {
  const _Purchase({required this.line, required this.accent});
  final PurchaseLine line;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final when = line.when;
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s12),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: AppTokens.tint(accent, amount: 0.14), borderRadius: BorderRadius.circular(AppTokens.rControl)),
          child: Icon(Icons.receipt_long_rounded, size: 18, color: accent),
        ),
        const SizedBox(width: AppTokens.s12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(line.id, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 13, weight: FontWeight.w700, color: t.ink)),
            Text('${line.itemCount} item(s) · ${line.method}${when == null ? '' : ' · ${dayLabel(when)}, ${timeLabel(when)}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 11, color: t.inkMuted)),
          ]),
        ),
        Text(formatNaira(line.total), style: AppType.mono(size: 14, weight: FontWeight.w800, color: t.ink)),
      ]),
    );
  }
}

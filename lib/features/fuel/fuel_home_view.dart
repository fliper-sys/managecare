import 'package:flutter/material.dart';

import '../../business_profiles/business_profiles.dart';
import '../../design/app_tokens.dart';
import '../../shared_features/session/owner_account_menu.dart';
import '../announcements/announcement_carousel.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/format.dart';
import 'fuel_home_data.dart';
import 'fuel_ops.dart';
import 'widgets/fuel_kit.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String dayLabel(DateTime d, DateTime now) {
  final a = DateTime(d.year, d.month, d.day);
  final b = DateTime(now.year, now.month, now.day);
  final diff = b.difference(a).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

String timeLabel(DateTime? d) {
  if (d == null) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// The v2 fuel station home. Pure presentation: no providers.
class FuelHomeView extends StatelessWidget {
  const FuelHomeView({
    super.key,
    required this.profile,
    required this.data,
    required this.ops,
    required this.onOp,
    required this.onPickDay,
    required this.onViewAll,
    required this.onRefresh,
    required this.onNotifications,
    this.now,
  });

  final BusinessProfile profile;
  final FuelHomeData data;
  final List<FuelOp> ops;
  final void Function(FuelOp op) onOp;
  final VoidCallback onPickDay;
  final VoidCallback onViewAll;
  final Future<void> Function() onRefresh;
  final VoidCallback onNotifications;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = profile.accent;
    final clock = now ?? DateTime.now();
    var i = 0;
    Widget stag(Widget w) => StaggerIn(index: i++, child: w);
    final attention = <(String, int)>[
      if (data.pendingReview > 0) ('Pump uploads waiting for review', data.pendingReview),
      if (data.declined > 0) ('Declined pump uploads', data.declined),
    ];

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: accent,
      child: LayoutBuilder(builder: (context, box) {
        // On wide screens the column is centred and capped.
        final side = box.maxWidth > fuelMaxContentWidth ? (box.maxWidth - fuelMaxContentWidth) / 2 : 0.0;
        return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(AppTokens.s16 + side, AppTokens.s8, AppTokens.s16 + side, AppTokens.s32),
        children: [
          stag(Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(data.businessName, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 11, weight: FontWeight.w700, color: t.inkMuted)),
                Text(profile.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink)),
              ]),
            ),
            SizedBox(
              width: 48,
              height: 48,
              child: ManageCard(
                padding: EdgeInsets.zero,
                onTap: onNotifications,
                semanticLabel: 'Notifications',
                child: Center(child: Icon(Icons.notifications_none, size: 20, color: t.ink)),
              ),
            ),
            const SizedBox(width: AppTokens.s8),
            SizedBox(
              width: 48,
              height: 48,
              child: ManageCard(
                padding: EdgeInsets.zero,
                onTap: () => showOwnerAccountMenu(context),
                semanticLabel: 'Account',
                child: Center(child: Icon(Icons.account_circle_outlined, size: 20, color: t.ink)),
              ),
            ),
          ])),
          const SizedBox(height: AppTokens.s12),
          stag(const AnnouncementCarousel()),
          stag(HeroKpiCard(
            accent: accent,
            label: profile.kpiLabel,
            amount: data.amount,
            format: (v) => formatNaira(v),
            deltaLabel: litresLabel(data.litres),
            subline: '${data.transactions} ${data.transactions == 1 ? 'sale' : 'sales'}',
            spark: const [],
            footerLeft: dayLabel(data.day, clock),
            footerRight: data.fuelProducts == 0 ? 'No fuel products' : '${litresLabel(data.stockLitres)} in stock',
          )),
          const SizedBox(height: AppTokens.s8),
          stag(Align(
            alignment: Alignment.centerLeft,
            child: ManageChip(label: dayLabel(data.day, clock), icon: Icons.calendar_today_rounded, on: false, accent: accent, onTap: onPickDay),
          )),
          if (attention.isNotEmpty) ...[
            const SizedBox(height: AppTokens.s12),
            stag(ManageCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text('Needs a look', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink))),
                const SizedBox(height: AppTokens.s8),
                for (final a in attention)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(child: Text(a.$1, style: AppType.sans(size: 12, color: t.inkMuted))),
                      _Count(a.$2, accent),
                    ]),
                  ),
              ]),
            )),
          ],
          const SizedBox(height: AppTokens.s16),
          stag(Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Semantics(header: true, child: Text('Operations', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink))),
          )),
          const SizedBox(height: AppTokens.s8),
          stag(LayoutBuilder(builder: (context, c) {
            const gap = AppTokens.s8;
            final cols = fuelColumns(c.maxWidth);
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(spacing: gap, runSpacing: gap, children: [
              for (final op in ops) SizedBox(width: w, child: _OpTile(op: op, accent: accent, onTap: () => onOp(op))),
            ]);
          })),
          const SizedBox(height: AppTokens.s16),
          stag(Row(children: [
            Expanded(child: Semantics(header: true, child: Text('Recent sales', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink)))),
            ManageChip(label: 'View all', on: false, accent: accent, onTap: onViewAll),
          ])),
          const SizedBox(height: AppTokens.s8),
          if (data.loading && data.recent.isEmpty)
            const SkeletonBlock(height: 64)
          else if (data.recent.isEmpty)
            stag(ManageCard(child: Center(child: Text('No pump sales ${dayLabel(data.day, clock).toLowerCase()}.', style: AppType.sans(size: 13, color: t.inkMuted)))))
          else
            for (final s in data.recent)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.s8),
                child: stag(ManageCard(
                  semanticLabel: 'Sale ${s.ref}, ${formatNairaPrecise(s.amount)}, ${litresLabel(s.litres)}',
                  child: Row(children: [
                    Icon(Icons.local_gas_station, color: accent),
                    const SizedBox(width: AppTokens.s12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Sale #${s.ref}', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
                        Text(timeLabel(s.at), style: AppType.sans(size: 12, color: t.inkMuted)),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(formatNairaPrecise(s.amount), style: AppType.mono(size: 14, weight: FontWeight.w700, color: t.ink)),
                      Text(litresLabel(s.litres), style: AppType.sans(size: 12, color: t.inkMuted)),
                    ]),
                  ]),
                )),
              ),
        ],
      );
      }),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.n, this.accent);
  final int n;
  final Color accent;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: AppTokens.tint(accent), borderRadius: BorderRadius.circular(999)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text('$n', style: AppType.mono(size: 12, weight: FontWeight.w800, color: accent)),
        ),
      );
}

class _OpTile extends StatelessWidget {
  const _OpTile({required this.op, required this.accent, required this.onTap});
  final FuelOp op;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ManageCard(
      onTap: onTap,
      semanticLabel: op.badge == null ? op.title : '${op.title}, ${op.badge} waiting',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Row(children: [
            DecoratedBox(
              decoration: BoxDecoration(color: AppTokens.tint(accent), borderRadius: BorderRadius.circular(AppTokens.rControl)),
              child: Padding(padding: const EdgeInsets.all(8), child: Icon(op.icon, size: 20, color: accent)),
            ),
            const Spacer(),
            if (op.badge != null) _Count(op.badge!, accent),
          ]),
          const SizedBox(height: AppTokens.s8),
          Text(op.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 13, weight: FontWeight.w700, color: t.ink)),
        ]),
      ),
    );
  }
}

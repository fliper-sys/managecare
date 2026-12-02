import 'package:flutter/material.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';

/// Shared pieces of the v2 fuel screens, so every fuel screen has the same
/// header, stat tiles, segmented switch and empty states.

/// Title row with a back button and optional trailing actions.
class FuelHeader extends StatelessWidget {
  const FuelHeader({super.key, required this.title, this.subtitle, this.trailing = const [], this.onBack});
  final String title;
  final String? subtitle;
  final List<Widget> trailing;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
      child: Row(children: [
        ManageIconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back_rounded, color: t.ink),
          onPressed: onBack ?? () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink)),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
          ]),
        ),
        ...trailing,
      ]),
    );
  }
}

/// A small figure card: label above, value below.
class FuelStat extends StatelessWidget {
  const FuelStat({super.key, required this.label, required this.value, this.loading = false});
  final String label;
  final String value;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: AppType.sans(size: 12, weight: FontWeight.w600, color: t.inkMuted)),
        const SizedBox(height: 4),
        if (loading)
          const SkeletonBlock(height: 18, width: 70)
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: AppType.mono(size: 16, weight: FontWeight.w700, color: t.ink)),
          ),
      ]),
    );
  }
}

/// A horizontal row of chips that behaves like tabs.
class FuelSegments extends StatelessWidget {
  const FuelSegments({super.key, required this.labels, required this.index, required this.onChanged, required this.accent});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
        children: [
          for (var i = 0; i < labels.length; i++) ManageChip(label: labels[i], on: index == i, accent: accent, onTap: () => onChanged(i)),
        ],
      ),
    );
  }
}

/// Centred empty or error state with an optional action.
class FuelMessage extends StatelessWidget {
  const FuelMessage({super.key, required this.title, this.body, this.action, this.onAction});
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.s24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, textAlign: TextAlign.center, style: AppType.sans(size: 16, weight: FontWeight.w700, color: t.ink)),
          if (body != null) ...[
            const SizedBox(height: AppTokens.s8),
            Text(body!, textAlign: TextAlign.center, style: AppType.sans(size: 13, color: t.inkMuted)),
          ],
          if (action != null) ...[
            const SizedBox(height: AppTokens.s16),
            TactilePressable(
              onTap: onAction,
              semanticLabel: action,
              child: Container(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 140),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s24),
                decoration: BoxDecoration(color: t.brand, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                child: Text(action!, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.onBrand)),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Skeleton rows for a list that is still loading.
class FuelListSkeleton extends StatelessWidget {
  const FuelListSkeleton({super.key, this.rows = 5});
  final int rows;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(AppTokens.s16),
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.s8),
            child: StaggerIn(index: i, child: const SkeletonBlock(height: 72, radius: AppTokens.rRow)),
          ),
      ],
    );
  }
}

/// Content never gets wider than this, so tablets and landscape phones keep a
/// readable column instead of stretched rows.
const double fuelMaxContentWidth = 720;

/// Tile columns for a given width: 2 on phones, 3 on large phones and small
/// tablets, 4 on wide screens.
int fuelColumns(double width) => width >= 900 ? 4 : (width >= 560 ? 3 : 2);

/// Centres [child] and caps its width.
class FuelPage extends StatelessWidget {
  const FuelPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: fuelMaxContentWidth), child: child),
      );
}

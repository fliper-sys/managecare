import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import 'badge_accountability_screen.dart';
import 'badge_math.dart';

/// The petroleum badge filter: shows nothing for other businesses. Pick a
/// badge (or all) and open its accountability. Used by the v2 fuel screens and
/// the old gas screens alike.
class PetroleumBadgeBar extends StatefulWidget {
  const PetroleumBadgeBar({
    super.key,
    this.productId,
    this.onGuidePressed,
    this.onBatchPressed,
  });

  /// When set, only badges assigned to this product are selectable.
  final String? productId;
  final VoidCallback? onGuidePressed;
  final VoidCallback? onBatchPressed;

  @override
  State<PetroleumBadgeBar> createState() => _PetroleumBadgeBarState();
}

class _PetroleumBadgeBarState extends State<PetroleumBadgeBar> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final id = context.read<BusinessProvider>().currentBusiness?.id;
      if (id != null && id.isNotEmpty) {
        final retail = context.read<RetailProvider>();
        retail.initialize(id);
        retail.loadPetroleumBadges();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final type = context
            .watch<BusinessProvider>()
            .currentBusiness
            ?.businessType
            .toLowerCase() ??
        '';
    if (!(type.contains('petroleum') || type.contains('petrol'))) {
      return const SizedBox.shrink();
    }
    final t = AppTokens.of(context);
    final retail = context.watch<RetailProvider>();
    final productId = widget.productId?.trim();
    final badges = productId == null || productId.isEmpty
        ? retail.petroleumBadges
        : retail.petroleumBadges.where((badge) {
            final badgeProductId =
                (badge['product_id'] ?? badge['productId'] ?? '').toString();
            return badgeProductId == productId;
          }).toList(growable: false);
    final selectedBadge = retail.selectedPetroleumBadge;
    final selectedProductId =
        (selectedBadge?['product_id'] ?? selectedBadge?['productId'] ?? '')
            .toString();
    final selectionMatchesProduct = productId == null ||
        productId.isEmpty ||
        (selectedBadge != null && selectedProductId == productId);
    final number =
        selectionMatchesProduct ? retail.selectedPetroleumBadgeNumber : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s12),
      child: ManageCard(
        padding: const EdgeInsets.fromLTRB(
            AppTokens.s16, AppTokens.s4, AppTokens.s4, AppTokens.s4),
        child: Row(children: [
          Icon(Icons.badge_outlined, size: 20, color: t.inkMuted),
          const SizedBox(width: AppTokens.s12),
          Expanded(
            child: TactilePressable(
              onTap: () => showActionSheet(context, title: 'Badge', items: [
                ActionSheetItem(
                    icon: Icons.all_inclusive_rounded,
                    label: 'All badges',
                    onTap: () => retail.selectPetroleumBadge(null)),
                for (final badge in badges)
                  ActionSheetItem(
                      icon: Icons.badge_outlined,
                      label: 'Badge ${badgeLabelNumber(badge)}',
                      onTap: () => retail.selectPetroleumBadge(badgeId(badge))),
              ]),
              semanticLabel: 'Choose badge',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppTokens.s12),
                child: Row(children: [
                  Expanded(
                      child: Text(
                          number == null ? 'All badges' : 'Badge $number',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.sans(
                              size: 14,
                              weight: FontWeight.w700,
                              color: t.ink))),
                  Icon(Icons.unfold_more_rounded, size: 18, color: t.inkFaint),
                ]),
              ),
            ),
          ),
          if (retail.isLoadingPetroleumBadges)
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s8),
                child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: t.brand))),
          if (widget.onGuidePressed != null)
            ManageIconButton(
              tooltip: 'Badge and upload guide',
              icon: Icon(Icons.info_outline, color: t.ink),
              onPressed: widget.onGuidePressed,
            ),
          if (widget.onBatchPressed != null)
            ManageIconButton(
              tooltip: 'Fuel stock batches',
              icon: Icon(Icons.inventory_2_outlined, color: t.ink),
              onPressed: widget.onBatchPressed,
            ),
          ManageIconButton(
            tooltip: 'Badge accountability',
            icon: Icon(Icons.fact_check_outlined, color: t.ink),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const BadgeAccountabilityScreen())),
          ),
        ]),
      ),
    );
  }
}

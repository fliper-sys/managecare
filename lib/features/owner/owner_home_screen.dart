import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/business_types.dart';
import '../../core/constants/routes.dart';
import '../../design/ambient_background.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../presentation/dashboard/owner/owner_dashboard_screen.dart' show OwnerQuickAction, ownerQuickActions;
import '../../providers/business_provider.dart';
import '../../shared_features/session/owner_account_menu.dart';
import '../../shared_features/session/support_whatsapp.dart';
import '../../shared_features/session/tenant_scope.dart';
import '../announcements/announcement_carousel.dart';
import 'owner_home_math.dart';

/// The v2 owner home for business types that do not have their own v2 profile
/// yet (pharmacy, restaurant, hotel, salon and the rest). It shows the same
/// tiles the old owner dashboard showed for that type, in the v2 design, with
/// the news carousel, plan summary and account menu on top.
class OwnerHomeScreen extends StatelessWidget {
  const OwnerHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const SizedBox.shrink();
    return TenantScope(tenantId: id, child: const _Body());
  }
}

class _Body extends StatefulWidget {
  const _Body();
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _search = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(OwnerQuickAction a) {
    if (a.opensSupportWhatsapp) {
      openSupportWhatsApp(context);
    } else if (a.route != null) {
      Navigator.of(context).pushNamed(a.route!, arguments: a.arguments);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final bp = context.watch<BusinessProvider>();
    final b = bp.currentBusiness;
    if (b == null) return const SizedBox.shrink();
    final accent = [t.brand, t.info, t.success, t.warning][accentSlot(b.businessType)];
    final all = ownerQuickActions(b.businessType);
    final tiles = filterTiles<OwnerQuickAction>(all, _q, (a) => a.title, (a) => a.subtitle);
    final left = daysLeft(b.subscriptionEndDate, DateTime.now());
    final width = MediaQuery.sizeOf(context).width;
    final cols = tileColumns(width > 720 ? 720 : width);

    Widget round(IconData icon, String label, VoidCallback onTap) => SizedBox(
          width: 48,
          height: 48,
          child: ManageCard(padding: EdgeInsets.zero, onTap: onTap, semanticLabel: label, child: Center(child: Icon(icon, size: 20, color: t.ink))),
        );

    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        maxContentWidth: 720,
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 0),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    StaggerIn(
                      index: 0,
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 11, weight: FontWeight.w700, color: t.inkMuted)),
                            Text(BusinessTypes.getName(b.businessType), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink)),
                          ]),
                        ),
                        round(Icons.notifications_none, 'Notifications', () => Navigator.of(context).pushNamed(Routes.notifications)),
                        const SizedBox(width: AppTokens.s8),
                        round(Icons.account_circle_outlined, 'Account', () => showOwnerAccountMenu(context)),
                      ]),
                    ),
                    const SizedBox(height: AppTokens.s12),
                    const StaggerIn(index: 1, child: AnnouncementCarousel()),
                    StaggerIn(
                      index: 2,
                      child: ManageCard(
                        onTap: () => Navigator.of(context).pushNamed(Routes.subscription),
                        semanticLabel: 'Open subscription',
                        padding: const EdgeInsets.all(AppTokens.s16),
                        child: Row(children: [
                          Icon(Icons.workspace_premium_outlined, color: accent),
                          const SizedBox(width: AppTokens.s12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${bp.normalizedSubscriptionTier} plan', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink)),
                              Text(left == null ? 'Tap to manage your plan' : '$left days left', style: AppType.sans(size: 12, color: left != null && left <= 7 ? t.warning : t.inkMuted)),
                            ]),
                          ),
                          Icon(Icons.chevron_right_rounded, color: t.inkFaint),
                        ]),
                      ),
                    ),
                    const SizedBox(height: AppTokens.s12),
                    StaggerIn(
                      index: 3,
                      child: ManageField(controller: _search, accent: accent, label: 'Search', hint: 'Find a tool', prefixIcon: Icons.search_rounded, onChanged: (v) => setState(() => _q = v)),
                    ),
                    const SizedBox(height: AppTokens.s12),
                  ]),
                ),
              ),
              if (tiles.isEmpty)
                SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Center(child: Text('Nothing matches your search', style: AppType.sans(size: 14, color: t.inkMuted)))))
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, 0, AppTokens.s16, AppTokens.s32),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: AppTokens.s12, crossAxisSpacing: AppTokens.s12, mainAxisExtent: 112),
                    delegate: SliverChildBuilderDelegate(
                      childCount: tiles.length,
                      (context, i) => StaggerIn(index: i % 8, child: _Tile(action: tiles[i], accent: accent, onTap: () => _open(tiles[i]))),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.action, required this.accent, required this.onTap});
  final OwnerQuickAction action;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ManageCard(
      onTap: onTap,
      semanticLabel: '${action.title}. ${action.subtitle}',
      padding: const EdgeInsets.all(AppTokens.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: AppTokens.tint(accent, amount: 0.16), borderRadius: BorderRadius.circular(AppTokens.rControl)),
          child: Icon(action.icon, size: 20, color: accent),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(action.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w800, color: t.ink)),
          Text(action.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
        ]),
      ]),
    );
  }
}

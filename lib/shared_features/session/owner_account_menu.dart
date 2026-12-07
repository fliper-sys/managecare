import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/routes.dart';
import '../../core/utils/worker_permissions.dart';
import '../../design/components/components.dart';
import '../../design/notify.dart';
import '../../design/status_island.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import 'business_switcher_sheet.dart';
import 'provider_adapter.dart';

/// Switches business the way the old owner dashboard did: the auth context,
/// then the user selection marker, then a synced switch in the business
/// provider. Reports failure instead of throwing.
Future<void> switchOwnerBusiness(BuildContext context, String businessId) async {
  final auth = context.read<AuthProvider>();
  final business = context.read<BusinessProvider>();
  final userId = auth.currentUser?.id;
  if (userId == null || business.isSwitchingBusiness) return;
  try {
    final target = business.userBusinesses.firstWhere((b) => b.id == businessId);
    final ok = await auth.switchBusiness(businessId);
    if (!ok) throw Exception(auth.errorMessage ?? 'Unable to switch business context');
    business.markUserSelection(userId);
    await business.switchToBusinessAndSync(userId: userId, selectedBusiness: target);
    if (context.mounted) notify(context, 'Now managing ${target.name}', subtitle: '', tone: IslandTone.ok);
  } catch (e) {
    if (context.mounted) notify(context, 'Could not switch business', subtitle: '$e', tone: IslandTone.warn);
  }
}

/// The owner's account menu on the v2 homes: switch or add a business,
/// workers, settings, profile, subscription and log out. These lived in the old
/// owner dashboard, so a v2 home needs them to be a real landing screen.
Future<void> showOwnerAccountMenu(BuildContext context) {
  final nav = Navigator.of(context);
  final business = context.read<BusinessProvider>();
  final auth = context.read<AuthProvider>();
  final user = auth.currentUser;
  final isOwner = auth.isOwnerUser;
  final canStaff = isOwner || (user != null && WorkerPermissions.canManageStaffForUser(user.role, user.permissions));

  Future<void> logout() async {
    final ok = await showManageDialog<bool>(
      context,
      title: 'Log out',
      message: 'Do you want to log out?',
      actions: const [DialogAction('Cancel', false), DialogAction('Log out', true, destructive: true)],
    );
    if (ok != true) return;
    try {
      await auth.logout();
      nav.pushNamedAndRemoveUntil(Routes.login, (r) => false);
    } catch (e) {
      if (context.mounted) notify(context, 'Logout failed', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  return showActionSheet(context, title: 'Account', items: [
    ActionSheetItem(
      icon: Icons.swap_horiz_rounded,
      label: 'Switch business',
      onTap: () => showBusinessSwitcher(
        context,
        state: sessionStateFrom(business),
        onSelect: (b) => switchOwnerBusiness(context, b.id),
        onAddBusiness: isOwner ? () => nav.pushNamed(Routes.businessSelection) : null,
      ),
    ),
    if (isOwner) ActionSheetItem(icon: Icons.add_business_outlined, label: 'Add a business', onTap: () => nav.pushNamed(Routes.businessSelection)),
    if (canStaff) ActionSheetItem(icon: Icons.groups_outlined, label: 'Workers', onTap: () => nav.pushNamed(Routes.workers)),
    ActionSheetItem(icon: Icons.settings_outlined, label: 'Settings', onTap: () => nav.pushNamed(Routes.settings)),
    ActionSheetItem(icon: Icons.account_circle_outlined, label: 'Profile', onTap: () => nav.pushNamed(Routes.profile)),
    if (isOwner) ActionSheetItem(icon: Icons.workspace_premium_outlined, label: 'Subscription', onTap: () => nav.pushNamed(Routes.subscription)),
    ActionSheetItem(icon: Icons.logout_rounded, label: 'Log out', onTap: logout),
  ]);
}

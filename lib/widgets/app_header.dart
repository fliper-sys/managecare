import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:async';

import '../services/managecare_api_client.dart';
// Text styles are now derived from Theme; specific AppTextStyles import removed

import '../providers/auth_provider.dart';
import 'profile_avatar.dart';
import '../providers/business_provider.dart';
import '../core/constants/routes.dart';
import '../services/snackbar_service.dart';

class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  /// If `showBusinessSwitcher` is false the business name and popup are hidden.
  const AppHeader({super.key, this.showBusinessSwitcher = true});

  final bool showBusinessSwitcher;

  @override
  Size get preferredSize => const Size.fromHeight(88);

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final bp = context.watch<BusinessProvider>();
    final user = auth.currentUser;
    final current = bp.currentBusiness;
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Container(
      color: Colors.transparent,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          // Use ProfileAvatar to show photo when available with caching
          ProfileAvatar(
            photoUrl: user?.photoUrl,
            initials: user?.initials ?? 'U',
            radius: 28,
            backgroundColor: colorScheme.primary.withAlpha((0.12 * 255).toInt()),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Welcome back', style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurface.withValues(alpha: 0.6))),
                Text(
                  user?.displayName ?? 'User',
                  style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (showBusinessSwitcher) ...[
                  const SizedBox(height: 2),
                  PopupMenuButton<String>(
                    tooltip: 'Select Business',
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    offset: const Offset(0, 40),
                    onSelected: (id) async {
                      final authRead = context.read<AuthProvider>();
                      final selected = bp.userBusinesses.firstWhere((b) => b.id == id);
                      try {
                        if (authRead.currentUser != null) {
                          // Protect explicit selection and persist preference
                          bp.markUserSelection(authRead.currentUser!.id);
                          await bp.setCurrentBusinessAndSave(authRead.currentUser!.id, selected);
                          // Refresh auth so in-memory user doc reflects the new currentBusinessId
                          await authRead.refresh();
                        } else {
                          await bp.setCurrentBusiness(selected);
                        }

                        // Provide immediate user feedback
                        SnackBarService.showSnackBar(context: context, message: 'Switched to "${selected.name}"');
                      } catch (e) {
                        SnackBarService.showError(context, 'Failed to switch business: $e');
                      }
                    },
                    itemBuilder: (_) => bp.userBusinesses.map((b) => PopupMenuItem(value: b.id, child: Text(b.name))).toList(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.storefront_rounded, size: 16, color: colorScheme.primary),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              current?.name ?? 'No business selected',
                              style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurface.withValues(alpha: 0.8), fontWeight: FontWeight.w500),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: colorScheme.onSurface.withValues(alpha: 0.5)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _HeaderNotificationButton(userId: user?.id),
        ],
      ),
    );
  }
}

class _HeaderNotificationButton extends StatefulWidget {
  const _HeaderNotificationButton({required this.userId});

  final String? userId;

  @override
  State<_HeaderNotificationButton> createState() =>
      _HeaderNotificationButtonState();
}

class _HeaderNotificationButtonState extends State<_HeaderNotificationButton> {
  int _unread = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void didUpdateWidget(covariant _HeaderNotificationButton old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId) _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final id = widget.userId;
    if (id == null || id.isEmpty) return;
    try {
      final response = await ManagecareApiClient.instance
          .get('/api/notifications/unread/$id', query: {'limit': 25});
      final rows = response is Map ? response['data'] : response;
      final count = rows is List ? rows.length : 0;
      if (mounted && count != _unread) setState(() => _unread = count);
    } catch (_) {
      // Keep the last known count when offline.
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final unreadCount = _unread;

    Future<void> open() async {
      await Navigator.pushNamed(context, Routes.notifications);
      _refresh();
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          onPressed: open,
          icon: Icon(Icons.notifications_rounded, color: color),
        ),
        if (unreadCount > 0)
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.error,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                unreadCount > 9 ? '9+' : '$unreadCount',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ),
          ),
      ],
    );
  }
}

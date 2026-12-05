import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/routes.dart';
import '../../data/repositories/admin_repository.dart';
import '../admin_destinations.dart';
import '../admin_top_menu.dart';
import 'daily_whatsapp_page.dart';

/// Home for the sub admin login: the top menu holds only the sections a sub
/// admin may open, plus change password and log out.
class SubAdminDashboardScreen extends StatelessWidget {
  const SubAdminDashboardScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    await Supabase.instance.client.auth.signOut();
    if (!context.mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil(Routes.marketerLogin, (r) => false);
  }

  Future<void> _changePassword(BuildContext context) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final formKey = GlobalKey<FormState>();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Password'),
        content: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'Current Password'), validator: (v) => (v == null || v.isEmpty) ? 'Required' : null),
            const SizedBox(height: 10),
            TextFormField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'New Password'), validator: (v) => (v == null || v.length < 6) ? 'At least 6 characters' : null),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (!(formKey.currentState?.validate() ?? false)) return;
              try {
                await AdminRepository().changeMyWorkerPassword(currentPassword: current.text.trim(), newPassword: next.text.trim());
                if (!ctx.mounted) return;
                Navigator.of(ctx).pop();
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password updated')));
              } catch (_) {
                if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Could not update password')));
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
    current.dispose();
    next.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AdminTopMenuShell(
      destinations: subAdminDestinations,
      pages: const [SubAdminDailyWhatsAppPage()],
      actions: [
        AdminMenuAction(Icons.lock_reset_rounded, 'Change password', () => _changePassword(context)),
        AdminMenuAction(Icons.logout_rounded, 'Log out', () => _logout(context)),
      ],
      onBack: () async => false, // the only way out of this login is Log out
    );
  }
}

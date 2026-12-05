import 'package:flutter/material.dart';

/// One entry in the app admin top menu.
class AdminDestination {
  final String key;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  const AdminDestination(this.key, this.label, this.icon, this.selectedIcon);
}

/// Platform admin sections, in the order they have always appeared.
const adminDestinations = <AdminDestination>[
  AdminDestination('dashboard', 'Dashboard', Icons.dashboard_outlined, Icons.dashboard_rounded),
  AdminDestination('business', 'Business', Icons.business_outlined, Icons.business_rounded),
  AdminDestination('payments', 'Payments', Icons.payments_outlined, Icons.payments_rounded),
  AdminDestination('users', 'Users', Icons.groups_outlined, Icons.groups_rounded),
  AdminDestination('restricted', 'Restricted', Icons.gpp_bad_outlined, Icons.gpp_bad_rounded),
  AdminDestination('expenses', 'Expenses', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded),
  AdminDestination('workers', 'Workers', Icons.badge_outlined, Icons.badge_rounded),
  AdminDestination('work', 'Work', Icons.task_alt_outlined, Icons.task_alt_rounded),
  AdminDestination('marketers', 'Marketers', Icons.campaign_outlined, Icons.campaign_rounded),
  AdminDestination('news', 'News & Messages', Icons.newspaper_outlined, Icons.newspaper_rounded),
  AdminDestination('settings', 'Settings', Icons.settings_outlined, Icons.settings_rounded),
];

/// The only section a sub admin may open.
const subAdminDestinations = <AdminDestination>[
  AdminDestination('daily_whatsapp', 'Daily WhatsApp', Icons.chat_outlined, Icons.chat_rounded),
];

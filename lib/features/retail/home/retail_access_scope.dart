import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import 'retail_tools.dart';

/// The signed-in person's retail access, read from the auth provider.
RetailAccess retailAccessOf(BuildContext context, {bool listen = true}) {
  final auth = listen ? context.watch<AuthProvider>() : context.read<AuthProvider>();
  final user = auth.currentUser;
  return RetailAccess.from(isOwner: auth.isOwnerUser, role: user?.role ?? '', permissions: user?.permissions ?? const <String>[]);
}

/// The message shown when someone taps something they may not open.
void explainLocked(BuildContext context, String what) =>
    notify(context, 'Not available to you', subtitle: 'Ask your admin to enable "$what"', tone: IslandTone.info);

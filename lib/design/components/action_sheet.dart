import 'package:flutter/material.dart';

import '../app_tokens.dart';
import '../app_type.dart';
import 'sheet_scaffold.dart';
import 'tactile_pressable.dart';

/// One row of a [showActionSheet].
@immutable
class ActionSheetItem {
  const ActionSheetItem({required this.icon, required this.label, required this.onTap, this.hint});
  final IconData icon;
  final String label;
  final String? hint;
  final VoidCallback onTap;
}

/// The v2 overflow menu: a bottom sheet of 56 dp rows. The sheet closes first,
/// then the row's action runs, so actions can open dialogs or push routes.
Future<void> showActionSheet(BuildContext context, {required String title, required List<ActionSheetItem> items}) async {
  final chosen = await showManageSheet<ActionSheetItem>(
    context,
    title: title,
    builder: (ctx) {
      final t = AppTokens.of(ctx);
      return Column(mainAxisSize: MainAxisSize.min, children: [
        for (final a in items)
          TactilePressable(
            onTap: () => Navigator.of(ctx).pop(a),
            semanticLabel: a.label,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(vertical: AppTokens.s8),
              child: Row(children: [
                Icon(a.icon, color: t.ink),
                const SizedBox(width: AppTokens.s16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(a.label, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                    if (a.hint != null) Text(a.hint!, style: AppType.sans(size: 12, color: t.inkMuted)),
                  ]),
                ),
              ]),
            ),
          ),
      ]);
    },
  );
  chosen?.onTap();
}

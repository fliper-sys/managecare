import 'package:flutter/material.dart';

import 'tactile_pressable.dart';

/// Header and row icon button for v2: the same spring press as every other
/// control, a 48 dp target, and a tooltip that doubles as the screen reader
/// label. Drop-in for IconButton(tooltip:, icon:, onPressed:).
class ManageIconButton extends StatelessWidget {
  const ManageIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: TactilePressable(
        onTap: onPressed,
        semanticLabel: tooltip,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(child: icon),
        ),
      ),
    );
  }
}

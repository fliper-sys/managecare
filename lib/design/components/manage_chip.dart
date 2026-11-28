import 'package:flutter/material.dart';

import '../app_tokens.dart';
import '../app_type.dart';
import 'tactile_pressable.dart';

/// Filter chip for v2: 40 dp tall, tinted with the accent when on.
class ManageChip extends StatelessWidget {
  const ManageChip({
    super.key,
    required this.label,
    required this.on,
    required this.accent,
    required this.onTap,
    this.icon,
    this.count,
  });

  final String label;
  final bool on;
  final Color accent;
  final VoidCallback onTap;
  final IconData? icon;

  /// Optional number shown after the label, e.g. how many items match.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final text = count == null ? label : '$label  $count';
    return Padding(
      padding: const EdgeInsets.only(right: AppTokens.s8),
      child: Semantics(
        selected: on,
        child: TactilePressable(
          onTap: onTap,
          semanticLabel: text,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? AppTokens.tint(accent) : t.raised,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: on ? accent : t.line),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 16, color: t.inkMuted), const SizedBox(width: 6)],
              Text(text, style: AppType.sans(size: 13, weight: FontWeight.w700, color: on ? t.ink : t.inkMuted)),
            ]),
          ),
        ),
      ),
    );
  }
}

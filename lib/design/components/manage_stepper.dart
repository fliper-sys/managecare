import 'package:flutter/material.dart';

import '../app_tokens.dart';
import '../app_type.dart';
import '../motion.dart';
import 'tactile_pressable.dart';

/// A quantity stepper: minus, the count (pops when it changes), plus. Both
/// buttons are 44 dp and go grey at the limits.
class ManageStepper extends StatelessWidget {
  const ManageStepper({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    required this.accent,
    this.min = 0,
    this.label = 'Quantity',
  });

  final int value;
  final int max;
  final int min;
  final Color accent;
  final String label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    Widget btn(IconData icon, String name, bool enabled, VoidCallback onTap, bool filled) => TactilePressable(
          onTap: enabled ? onTap : null,
          semanticLabel: '$name $label',
          child: Opacity(
            opacity: enabled ? 1 : 0.35,
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: filled ? accent : t.raised,
                borderRadius: BorderRadius.circular(AppTokens.rControl),
                border: filled ? null : Border.all(color: t.line),
              ),
              child: Icon(icon, size: 20, color: filled ? t.onAccent : t.ink),
            ),
          ),
        );

    return Row(mainAxisSize: MainAxisSize.min, children: [
      btn(Icons.remove_rounded, 'Fewer', value > min, () => onChanged(value - 1), false),
      SizedBox(
        width: 44,
        child: TweenAnimationBuilder<double>(
          key: ValueKey<int>(value),
          tween: Tween<double>(begin: 1.3, end: 1),
          duration: Motion.scaled(context, Motion.press),
          curve: Motion.bounce,
          builder: (context, v, child) => Transform.scale(scale: v, child: child),
          child: Text('$value', textAlign: TextAlign.center, style: AppType.mono(size: 16, weight: FontWeight.w700, color: t.ink)),
        ),
      ),
      btn(Icons.add_rounded, 'More', value < max, () => onChanged(value + 1), true),
    ]);
  }
}

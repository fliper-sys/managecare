import 'package:flutter/material.dart';

import '../app_tokens.dart';
import '../app_type.dart';
import '../motion.dart';
import 'tactile_pressable.dart';

/// One action row in a [showManageDialog].
class DialogAction<T> {
  const DialogAction(this.label, this.value, {this.primary = false, this.destructive = false});
  final String label;
  final T value;
  final bool primary;
  final bool destructive;
}

/// The v2 dialog: a raised card that scales and fades in with the demo's
/// bounce, tactile buttons at least 48 dp high, no Material AlertDialog.
/// Returns the tapped action's value, or null when dismissed.
Future<T?> showManageDialog<T>(
  BuildContext context, {
  required String title,
  String? message,
  Widget? body,
  required List<DialogAction<T>> actions,
  Color? accent,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: AppTokens.deepen(AppTokens.of(context).page, 1).withOpacity(0.65),
    transitionDuration: Motion.scaled(context, Motion.press),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Motion.bounce, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: anim,
        child: ScaleTransition(scale: Tween<double>(begin: 0.92, end: 1).animate(curved), child: child),
      );
    },
    pageBuilder: (ctx, _, __) {
      final t = AppTokens.of(ctx);
      final tone = accent ?? t.brand;
      final bottom = MediaQuery.of(ctx).viewInsets.bottom;
      return SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(AppTokens.s24, AppTokens.s24, AppTokens.s24, AppTokens.s24 + bottom),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Material(
                color: t.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTokens.rCard + 8),
                  side: BorderSide(color: t.line),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.s24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(header: true, child: Text(title, style: AppType.sans(size: 18, weight: FontWeight.w800, color: t.ink))),
                      if (message != null) ...[
                        const SizedBox(height: AppTokens.s8),
                        Text(message, style: AppType.sans(size: 14, color: t.inkMuted, height: 1.4)),
                      ],
                      if (body != null) ...[const SizedBox(height: AppTokens.s16), body],
                      const SizedBox(height: AppTokens.s24),
                      for (final a in actions) ...[
                        _DialogButton<T>(action: a, accent: tone),
                        const SizedBox(height: AppTokens.s8),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _DialogButton<T> extends StatelessWidget {
  const _DialogButton({required this.action, required this.accent});
  final DialogAction<T> action;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final fill = action.destructive ? t.danger : accent;
    final filled = action.primary || action.destructive;
    return TactilePressable(
      onTap: () => Navigator.of(context).pop(action.value),
      semanticLabel: action.label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? fill : t.raised,
          borderRadius: BorderRadius.circular(AppTokens.rControl),
          border: filled ? null : Border.all(color: t.line),
        ),
        child: Text(
          action.label,
          style: AppType.sans(size: 14, weight: FontWeight.w700, color: filled ? t.onAccent : t.ink),
        ),
      ),
    );
  }
}

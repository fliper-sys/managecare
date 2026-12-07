import 'package:flutter/material.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../auth_math.dart';

/// One line of the brand panel: an icon and two lines of copy.
class AuthPoint {
  const AuthPoint(this.icon, this.title, this.subtitle);
  final IconData icon;
  final String title;
  final String subtitle;
}

/// The shared frame of the v2 login and register screens: the ambient ground,
/// a brand panel (beside the form on wide screens, a compact header on phones),
/// and the form card. The screens only provide copy and fields.
class AuthShell extends StatelessWidget {
  const AuthShell({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.body,
    required this.points,
    required this.form,
    this.onMarkTap,
    this.onBack,
  });

  final String eyebrow;
  final String title;
  final String body;
  final List<AuthPoint> points;
  final Widget form;

  /// Called when the brand mark is tapped (the hidden admin entry on login).
  final VoidCallback? onMarkTap;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Scaffold(
      backgroundColor: t.page,
      body: AmbientBackground(
        accent: t.brand,
        child: SafeArea(
          child: LayoutBuilder(builder: (context, c) {
            final wide = authIsWide(c.maxWidth);
            final hero = _Hero(eyebrow: eyebrow, title: title, body: body, points: points, wide: wide, onMarkTap: onMarkTap);
            final card = ManageCard(padding: EdgeInsets.all(wide ? AppTokens.s32 : AppTokens.s24), child: form);
            return SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: wide ? AppTokens.s32 : AppTokens.s16, vertical: AppTokens.s16),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 1100 : 480, minHeight: c.maxHeight - 2 * AppTokens.s16),
                  child: wide
                      ? Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                          Expanded(flex: 11, child: Padding(padding: const EdgeInsets.only(right: AppTokens.s32), child: StaggerIn(index: 0, child: hero))),
                          Expanded(flex: 10, child: StaggerIn(index: 1, child: card)),
                        ])
                      : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (onBack != null) Align(alignment: Alignment.centerLeft, child: ManageIconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: onBack!, tooltip: 'Back')),
                          StaggerIn(index: 0, child: hero),
                          const SizedBox(height: AppTokens.s24),
                          StaggerIn(index: 1, child: card),
                        ]),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.eyebrow, required this.title, required this.body, required this.points, required this.wide, this.onMarkTap});
  final String eyebrow;
  final String title;
  final String body;
  final List<AuthPoint> points;
  final bool wide;
  final VoidCallback? onMarkTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final align = wide ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    return Column(
      crossAxisAlignment: align,
      children: [
        TactilePressable(
          onTap: onMarkTap,
          semanticLabel: 'ManageCare',
          child: Container(
            width: wide ? 72 : 60,
            height: wide ? 72 : 60,
            decoration: BoxDecoration(
              color: t.raised,
              borderRadius: BorderRadius.circular(AppTokens.rCard),
              border: Border.all(color: t.line),
              boxShadow: [BoxShadow(color: AppTokens.tint(t.brand, amount: 0.25), blurRadius: 28, offset: const Offset(0, 10))],
            ),
            padding: const EdgeInsets.all(AppTokens.s12),
            child: Image.asset('assets/app_icon.png', fit: BoxFit.contain, errorBuilder: (_, __, ___) => Icon(Icons.business_center_rounded, color: t.brand, size: 28)),
          ),
        ),
        const SizedBox(height: AppTokens.s16),
        Text(eyebrow.toUpperCase(), textAlign: wide ? TextAlign.start : TextAlign.center, style: AppType.sans(size: 11, weight: FontWeight.w800, color: t.brand, height: 1.2)),
        const SizedBox(height: AppTokens.s8),
        Text(title, textAlign: wide ? TextAlign.start : TextAlign.center, style: AppType.sans(size: wide ? 36 : 26, weight: FontWeight.w800, color: t.ink, height: 1.12)),
        const SizedBox(height: AppTokens.s12),
        Text(body, textAlign: wide ? TextAlign.start : TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted, height: 1.5)),
        if (wide) ...[
          const SizedBox(height: AppTokens.s24),
          for (final p in points)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s12),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: AppTokens.tint(t.brand, amount: 0.14), borderRadius: BorderRadius.circular(AppTokens.rControl)),
                  child: Icon(p.icon, size: 20, color: t.brand),
                ),
                const SizedBox(width: AppTokens.s12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.title, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
                    Text(p.subtitle, style: AppType.sans(size: 12, color: t.inkMuted)),
                  ]),
                ),
              ]),
            ),
        ],
      ],
    );
  }
}

/// The full-width primary action. Shows a spinner and ignores taps while busy.
class AuthButton extends StatelessWidget {
  const AuthButton({super.key, required this.label, required this.onTap, this.busy = false, this.icon});
  final String label;
  final VoidCallback onTap;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: busy ? null : onTap,
      semanticLabel: label,
      child: Container(
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: busy ? AppTokens.tint(t.brand, amount: 0.55) : t.brand,
          borderRadius: BorderRadius.circular(AppTokens.rControl),
          boxShadow: busy ? null : [BoxShadow(color: AppTokens.tint(t.brand, amount: 0.35), blurRadius: 20, offset: const Offset(0, 8))],
        ),
        child: busy
            ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: t.onBrand))
            : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(label, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onBrand)),
                if (icon != null) ...[const SizedBox(width: AppTokens.s8), Icon(icon, size: 18, color: t.onBrand)],
              ]),
      ),
    );
  }
}

/// Show/hide button for password fields.
class VisibilityToggle extends StatelessWidget {
  const VisibilityToggle({super.key, required this.visible, required this.onTap});
  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return IconButton(
      tooltip: visible ? 'Hide password' : 'Show password',
      onPressed: onTap,
      icon: Icon(visible ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: t.inkMuted, size: 20),
    );
  }
}

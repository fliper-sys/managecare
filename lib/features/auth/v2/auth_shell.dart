import 'package:flutter/material.dart';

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

/// Shared responsive frame for the v2 login and registration screens.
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
  final VoidCallback? onMarkTap;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFF081126),
      body: Stack(
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF081126),
                  Color(0xFF0D2445),
                  Color(0xFF13386A),
                ],
              ),
            ),
            child: SizedBox.expand(),
          ),
          Positioned(
            top: -110,
            right: -70,
            child: _AuthGlow(color: const Color(0xFF27D2A2).withOpacity(0.13)),
          ),
          Positioned(
            bottom: -130,
            left: -90,
            child: _AuthGlow(color: const Color(0xFFF3B35C).withOpacity(0.12)),
          ),
          SafeArea(
            child: LayoutBuilder(builder: (context, constraints) {
              final wide = authIsWide(constraints.maxWidth);
              final hero = _Hero(
                eyebrow: eyebrow,
                title: title,
                body: body,
                points: points,
                wide: wide,
                onMarkTap: onMarkTap,
              );
              final card = Container(
                padding: EdgeInsets.all(wide ? AppTokens.s32 : AppTokens.s24),
                decoration: BoxDecoration(
                  color: t.brightness == Brightness.dark
                      ? const Color(0xFF0F1D36).withOpacity(0.97)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: Colors.white.withOpacity(0.12)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.24),
                      blurRadius: 40,
                      offset: const Offset(0, 20),
                    ),
                  ],
                ),
                child: form,
              );

              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 40 : AppTokens.s16,
                  vertical: wide ? 28 : AppTokens.s16,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: wide ? 1180 : 560,
                      minHeight: constraints.maxHeight - AppTokens.s32,
                    ),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                flex: 11,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 32),
                                  child: StaggerIn(index: 0, child: hero),
                                ),
                              ),
                              Expanded(
                                flex: 10,
                                child: StaggerIn(index: 1, child: card),
                              ),
                            ],
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (onBack != null)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: ManageIconButton(
                                    icon: const Icon(Icons.arrow_back_rounded),
                                    onPressed: onBack!,
                                    tooltip: 'Back',
                                  ),
                                ),
                              StaggerIn(index: 0, child: hero),
                              const SizedBox(height: AppTokens.s24),
                              StaggerIn(index: 1, child: card),
                            ],
                          ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

/// The full-width primary action. Shows progress and ignores taps while busy.
class AuthButton extends StatelessWidget {
  const AuthButton({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.icon,
  });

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
          boxShadow: busy
              ? null
              : [
                  BoxShadow(
                    color: AppTokens.tint(t.brand, amount: 0.35),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
        ),
        child: busy
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: t.onBrand,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: AppType.sans(
                      size: 15,
                      weight: FontWeight.w800,
                      color: t.onBrand,
                    ),
                  ),
                  if (icon != null) ...[
                    const SizedBox(width: AppTokens.s8),
                    Icon(icon, size: 18, color: t.onBrand),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Accessible show/hide control for password fields.
class VisibilityToggle extends StatelessWidget {
  const VisibilityToggle({
    super.key,
    required this.visible,
    required this.onTap,
  });

  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return IconButton(
      tooltip: visible ? 'Hide password' : 'Show password',
      onPressed: onTap,
      icon: Icon(
        visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        color: t.inkMuted,
        size: 20,
      ),
    );
  }
}

class _AuthGlow extends StatelessWidget {
  const _AuthGlow({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: 300,
          height: 300,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(color: color, blurRadius: 100, spreadRadius: 24)
            ],
          ),
        ),
      );
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.eyebrow,
    required this.title,
    required this.body,
    required this.points,
    required this.wide,
    this.onMarkTap,
  });

  final String eyebrow;
  final String title;
  final String body;
  final List<AuthPoint> points;
  final bool wide;
  final VoidCallback? onMarkTap;

  @override
  Widget build(BuildContext context) {
    final align = wide ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    return Column(
      crossAxisAlignment: align,
      children: [
        TactilePressable(
          onTap: onMarkTap,
          semanticLabel: 'ManageCare',
          child: Container(
            width: wide ? 92 : 72,
            height: wide ? 92 : 72,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0x33FFFFFF), Color(0x18FFFFFF)],
              ),
              border: Border.all(color: Colors.white.withOpacity(0.18)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.18),
                  blurRadius: 28,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: Image.asset(
              'assets/app_icon.png',
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.business_center_rounded,
                color: Colors.white,
                size: 34,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppTokens.s16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Text(
            eyebrow.toUpperCase(),
            textAlign: TextAlign.center,
            style: AppType.sans(
              size: 11,
              weight: FontWeight.w800,
              color: const Color(0xFFE7F1FF),
            ),
          ),
        ),
        const SizedBox(height: AppTokens.s16),
        Text(
          title,
          textAlign: wide ? TextAlign.left : TextAlign.center,
          style: AppType.sans(
            size: wide ? 42 : 30,
            weight: FontWeight.w900,
            color: Colors.white,
            height: 1.08,
          ),
        ),
        const SizedBox(height: AppTokens.s12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Text(
            body,
            textAlign: wide ? TextAlign.left : TextAlign.center,
            style: AppType.sans(
              size: 14,
              color: Colors.white.withOpacity(0.78),
              height: 1.55,
            ),
          ),
        ),
        if (wide) ...[
          const SizedBox(height: AppTokens.s24),
          for (final point in points)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.09),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white.withOpacity(0.1)),
                    ),
                    child: Icon(point.icon,
                        size: 20, color: const Color(0xFF7DD3FC)),
                  ),
                  const SizedBox(width: AppTokens.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          point.title,
                          style: AppType.sans(
                            size: 14,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          point.subtitle,
                          style: AppType.sans(
                            size: 12,
                            color: Colors.white.withOpacity(0.68),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../business_profiles/business_profile.dart';
import '../../design/ambient_background.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import 'business_session.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Shown for a v2 business whose plan has lapsed. It explains what happened,
/// offers renewal and a way to another business. It does not delete or hide
/// any data.
class ExpiredPlanScreen extends StatelessWidget {
  const ExpiredPlanScreen({super.key, required this.business, required this.profile, this.onRenew, this.onSwitch});
  final BusinessRef business;
  final BusinessProfile? profile;
  final VoidCallback? onRenew;
  final VoidCallback? onSwitch;

  @override
  Widget build(BuildContext context) {
    final end = business.planEnd;
    final when = end == null ? null : '${end.day} ${_months[end.month - 1]} ${end.year}';
    return _Panel(
      accent: profile?.accent,
      icon: Icons.lock_clock_rounded,
      title: '${business.name} needs a plan',
      body: when == null
          ? 'The plan for this business is not active. Your records are safe.'
          : 'The plan for this business ended on $when. Your records are safe and come back as soon as it is renewed.',
      primary: onRenew == null ? null : _Act('Renew plan', onRenew!),
      secondary: onSwitch == null ? null : _Act('Switch business', onSwitch!),
    );
  }
}

/// Shown when a business has no type saved, so the app cannot pick a home
/// screen for it. The person can carry on to the standard dashboard.
class UnknownTypeScreen extends StatelessWidget {
  const UnknownTypeScreen({super.key, required this.business, this.onContinue, this.onSwitch});
  final BusinessRef business;
  final VoidCallback? onContinue;
  final VoidCallback? onSwitch;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      accent: null,
      icon: Icons.help_outline_rounded,
      title: 'What kind of business is ${business.name}?',
      body: 'This business has no type saved, so the app cannot choose the right screens. You can continue with the standard dashboard, or switch to another business.',
      primary: onContinue == null ? null : _Act('Continue to dashboard', onContinue!),
      secondary: onSwitch == null ? null : _Act('Switch business', onSwitch!),
    );
  }
}

class _Act {
  const _Act(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
}

class _Panel extends StatelessWidget {
  const _Panel({required this.accent, required this.icon, required this.title, required this.body, this.primary, this.secondary});
  final Color? accent;
  final IconData icon;
  final String title;
  final String body;
  final _Act? primary;
  final _Act? secondary;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final a = accent ?? t.brand;
    return Scaffold(
      body: AmbientBackground(
        accent: a,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppTokens.s24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(color: AppTokens.tint(a), shape: BoxShape.circle),
                    child: Icon(icon, size: 32, color: a),
                  ),
                  const SizedBox(height: AppTokens.s16),
                  Semantics(
                    header: true,
                    child: Text(title, textAlign: TextAlign.center, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink)),
                  ),
                  const SizedBox(height: AppTokens.s8),
                  Text(body, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
                  const SizedBox(height: AppTokens.s24),
                  if (primary != null)
                    TactilePressable(
                      onTap: primary!.onTap,
                      semanticLabel: primary!.label,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 52),
                        alignment: Alignment.center,
                        width: double.infinity,
                        decoration: BoxDecoration(color: a, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                        child: Text(primary!.label, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                      ),
                    ),
                  if (secondary != null) ...[
                    const SizedBox(height: AppTokens.s8),
                    TactilePressable(
                      onTap: secondary!.onTap,
                      semanticLabel: secondary!.label,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        alignment: Alignment.center,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: t.raised,
                          borderRadius: BorderRadius.circular(AppTokens.rControl),
                          border: Border.all(color: t.line),
                        ),
                        child: Text(secondary!.label, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

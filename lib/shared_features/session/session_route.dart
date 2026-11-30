import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/routes.dart';
import '../../providers/business_provider.dart';
import '../ui_v2.dart';
import 'business_session.dart';
import 'business_switcher_sheet.dart';
import 'provider_adapter.dart';
import 'session_gate.dart';
import 'session_screens.dart';

/// Puts the session rules in front of a dashboard route without changing it.
///
/// It steps in only when a business is selected and ready:
///  - no type saved: the unknown-type screen, with a way to carry on;
///  - plan lapsed on a business whose type is already on v2: the renewal screen.
/// Everything else (loading, errors, no business, legacy types, expired plans
/// on legacy types) shows [child] exactly as before, so the old flows and
/// their own subscription checks are untouched.
class SessionRoute extends StatefulWidget {
  const SessionRoute({super.key, required this.child});
  final Widget child;

  @override
  State<SessionRoute> createState() => _SessionRouteState();
}

class _SessionRouteState extends State<SessionRoute> {
  /// Businesses the person chose to continue with despite no type.
  final _continued = <String>{};

  void _switch(BusinessSessionState state) {
    final provider = context.read<BusinessProvider>();
    showBusinessSwitcher(
      context,
      state: state,
      onSelect: (b) => provider.switchBusiness(b.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BusinessProvider>();
    final state = sessionStateFrom(provider);
    if (state.phase != SessionPhase.ready) return widget.child;
    return SessionGate(
      state: state,
      v2Builder: (_, __, ___) => widget.child,
      legacyBuilder: (_, __) => widget.child,
      expiredBuilder: (_, b, r) {
        if (!UiV2.enabledFor(b.type.trim().toLowerCase())) return widget.child;
        return ExpiredPlanScreen(
          business: b,
          profile: r.profile,
          onRenew: () => Navigator.of(context).pushNamed(Routes.subscription),
          onSwitch: () => _switch(state),
        );
      },
      unknownTypeBuilder: (_, b) {
        if (_continued.contains(b.id)) return widget.child;
        return UnknownTypeScreen(
          business: b,
          onContinue: () => setState(() => _continued.add(b.id)),
          onSwitch: () => _switch(state),
        );
      },
    );
  }
}

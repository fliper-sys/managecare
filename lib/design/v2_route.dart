import 'package:flutter/material.dart';

import 'motion.dart';

/// Page route for v2 screens: the new page eases up and in on the demo's
/// curve while the old one drifts back. Instant when motion is reduced.
Route<T> v2Route<T>(WidgetBuilder builder, {RouteSettings? settings}) {
  return PageRouteBuilder<T>(
    settings: settings,
    transitionDuration: Motion.enter,
    reverseTransitionDuration: Motion.sheet,
    pageBuilder: (context, _, __) => builder(context),
    transitionsBuilder: (context, animation, secondary, child) {
      if (Motion.reduced(context)) return child;
      final enter = CurvedAnimation(parent: animation, curve: Motion.smooth, reverseCurve: Curves.easeIn);
      final back = CurvedAnimation(parent: secondary, curve: Motion.smooth);
      return FadeTransition(
        opacity: Tween<double>(begin: 0, end: 1).animate(enter),
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.04), end: Offset.zero).animate(enter),
          child: ScaleTransition(
            scale: Tween<double>(begin: 1, end: 0.98).animate(back),
            child: child,
          ),
        ),
      );
    },
  );
}

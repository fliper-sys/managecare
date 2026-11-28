import 'package:flutter/material.dart';

import 'status_island.dart';

/// One call for every transient confirmation or problem in UI v2 screens.
/// Replaces SnackBars with the demo's status island.
///
///   notify(context, 'Sale recorded', subtitle: '₦12,500', badge: 'SAVED');
///   notify(context, 'Not in stock', subtitle: 'Indomie', tone: IslandTone.warn);
void notify(
  BuildContext context,
  String title, {
  String subtitle = '',
  String? badge,
  IslandTone tone = IslandTone.ok,
}) {
  StatusIsland.show(
    context,
    title: title,
    subtitle: subtitle,
    badge: badge ??
        switch (tone) {
          IslandTone.ok => 'OK',
          IslandTone.info => 'INFO',
          IslandTone.warn => 'CHECK',
        },
    tone: tone,
    hold: tone == IslandTone.warn ? const Duration(milliseconds: 4200) : const Duration(milliseconds: 2600),
  );
}

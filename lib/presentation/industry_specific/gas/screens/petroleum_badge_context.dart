import 'package:flutter/material.dart';

import '../../../../features/fuel/badge/badge_accountability_screen.dart';
import '../../../../features/fuel/badge/badge_bar.dart';
import 'petroleum_badge_guide_screen.dart';
import 'petroleum_batch_list_screen.dart';

String petroleumBadgeAllocationSummary(
  List<Map<String, dynamic>> badges,
  dynamic rawAllocations,
) {
  if (rawAllocations is! List || rawAllocations.isEmpty) return '';
  final labels = <String>[];
  for (final raw in rawAllocations) {
    if (raw is! Map) continue;
    final allocation = Map<String, dynamic>.from(raw);
    if (allocation['legacy_unallocated'] == true) {
      labels.add('Legacy unallocated · ${allocation['quantity'] ?? 0}');
      continue;
    }
    final id = (allocation['badge_id'] ??
            allocation['badgeId'] ??
            allocation['badge_batch_id'] ??
            '')
        .toString();
    final badge = badges.where((item) =>
        (item['id'] ?? item['badge_id'] ?? item['badgeId'] ?? '').toString() ==
        id);
    final record = badge.isEmpty ? null : badge.first;
    final code = (record?['badge_code'] ??
            record?['badgeCode'] ??
            record?['badge_number'] ??
            record?['badgeNumber'] ??
            id)
        .toString();
    final quantity = allocation['quantity'];
    labels.add('$code${quantity == null ? '' : ' · $quantity'}');
  }
  return labels.join(', ');
}

/// Keeps the existing gas-screen API while using the redesign-v2 badge bar.
class PetroleumBadgeContextBar extends StatelessWidget {
  const PetroleumBadgeContextBar({super.key, this.productId});

  /// When present, only badges assigned to this pump's product are selectable.
  final String? productId;

  @override
  Widget build(BuildContext context) => PetroleumBadgeBar(
        productId: productId,
        onGuidePressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const PetroleumBadgeGuideScreen(),
          ),
        ),
        onBatchPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const PetroleumBatchListScreen(),
          ),
        ),
      );
}

class PetroleumBadgeAccountabilityScreen extends StatelessWidget {
  const PetroleumBadgeAccountabilityScreen({super.key});

  @override
  Widget build(BuildContext context) => const BadgeAccountabilityScreen();
}

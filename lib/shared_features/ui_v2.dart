import 'package:flutter/foundation.dart';

import '../business_profiles/business_profiles.dart';

/// Switch for the v2 screens, checked where the router builds a business's
/// home and sales screens.
///
/// v2 is ON by default: with no flag every migrated business type (retail,
/// bakery, petroleum, gas) gets the v2 screens from login onward, and a type
/// that has no migrated profile stays on its legacy screens. The flag only
/// narrows or switches this off:
///
///   flutter run                               (default: all migrated types)
///   flutter run --dart-define=UI_V2=retail    (only retail)
///   flutter run --dart-define=UI_V2=off       (legacy everywhere, a rollback)
class UiV2 {
  const UiV2._();

  static const String _buildFlag = String.fromEnvironment('UI_V2', defaultValue: 'all');

  /// Runtime override, for a hidden settings switch on pilot devices.
  static final ValueNotifier<Set<String>> overrides =
      ValueNotifier<Set<String>>(<String>{});

  static bool enabledFor(
    String businessType, {
    String? buildFlag,
    Set<String>? overrideSet,
  }) {
    final id = businessType.trim().toLowerCase();
    if (id.isEmpty) return false;
    if (BusinessProfiles.forType(id) == null) return false;

    final flags = (buildFlag ?? _buildFlag)
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();
    final o = (overrideSet ?? overrides.value).map((e) => e.toLowerCase()).toSet();

    if (flags.contains('off') || flags.contains('none')) return o.contains(id);
    return flags.contains('all') || flags.contains(id) || o.contains(id);
  }

  /// The generic v2 owner home (for types without their own profile) is on
  /// unless v2 is switched off with `UI_V2=off`.
  static bool genericOwnerHome({String? buildFlag}) {
    final flags = (buildFlag ?? _buildFlag).split(',').map((e) => e.trim().toLowerCase()).toSet();
    return !(flags.contains('off') || flags.contains('none'));
  }

  /// The v2 login and register screens are on unless `UI_V2=off`.
  static bool authScreens({String? buildFlag}) => genericOwnerHome(buildFlag: buildFlag);
}

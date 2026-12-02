import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../business_profiles/business_profiles.dart';
import '../providers/business_provider.dart';

/// The profile of the business the app is currently showing. Shared catalogue
/// screens (retail and bakery) read this instead of naming a business type, so
/// one screen serves every type on the same template. Falls back to retail.
BusinessProfile activeProfile(BuildContext context) {
  final type = context.select<BusinessProvider, String>((p) => p.currentBusiness?.businessType ?? '');
  return BusinessProfiles.forType(type) ?? retailProfile;
}

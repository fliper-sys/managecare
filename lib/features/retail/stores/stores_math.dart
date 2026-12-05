/// Pure rules for the retail stores and suppliers screens.
library;

const storeLimitMessage = 'Your subscription allows only one store. Upgrade to add more stores.';

/// Tier 1 may have one store only.
bool storeLimitReached(String? subscriptionTier, int storeCount) =>
    (subscriptionTier ?? '').toLowerCase() == 'tier1' && storeCount >= 1;

Map<String, String> validateStore({required String name, required String location}) => {
      if (name.trim().isEmpty) 'name': 'Required',
      if (location.trim().isEmpty) 'location': 'Required',
    };

Map<String, String> validateSupplier({required String name, required String contact, required String email}) => {
      if (name.trim().isEmpty) 'name': 'Name is required',
      if (contact.trim().isEmpty) 'contact': 'Contact is required',
      if (email.trim().isEmpty) 'email': 'Email is required',
    };

/// Empty text becomes null for the optional fields.
String? orNull(String s) => s.trim().isEmpty ? null : s.trim();

String initialOf(String name) => name.trim().isEmpty ? 'S' : name.trim()[0].toUpperCase();

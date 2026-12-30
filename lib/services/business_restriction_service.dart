import 'managecare_api_client.dart';

class BusinessRestrictionState {
  final String businessId;
  final String businessName;
  final bool isRestricted;
  final String restrictionReason;
  final String customerCareWhatsapp;

  const BusinessRestrictionState({
    required this.businessId,
    required this.businessName,
    required this.isRestricted,
    required this.restrictionReason,
    required this.customerCareWhatsapp,
  });
}

class BusinessRestrictionService {
  final ManagecareApiClient _api;

  BusinessRestrictionService({ManagecareApiClient? api})
      : _api = api ?? ManagecareApiClient.instance;

  String _readString(dynamic value) {
    return value?.toString().trim() ?? '';
  }

  /// Asks the ManageCare API for the restriction state. With a [businessId]
  /// that business is checked; otherwise the signed-in user's own business.
  /// Returns null when nothing can be resolved or the call fails.
  Future<BusinessRestrictionState?> getRestrictionState({
    String? userId,
    String? businessId,
  }) async {
    try {
      final id = _readString(businessId);
      final response = id.isNotEmpty
          ? await _api.get('/api/businesses/$id/restriction')
          : await _api.get('/api/businesses/restriction/current');
      if (response is! Map) return null;
      final data = Map<String, dynamic>.from(response);
      return BusinessRestrictionState(
        businessId: _readString(data['business_id']),
        businessName: _readString(data['business_name']),
        isRestricted: data['is_restricted'] == true,
        restrictionReason: _readString(data['restriction_reason']),
        customerCareWhatsapp: _readString(data['customer_care_whatsapp']),
      );
    } catch (_) {
      return null;
    }
  }

  String buildWhatsAppUrl(String phoneNumber, {String? message}) {
    final digits = phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');
    final query = Uri.encodeComponent(message ?? '');
    if (query.isEmpty) {
      return 'https://wa.me/$digits';
    }
    return 'https://wa.me/$digits?text=$query';
  }
}

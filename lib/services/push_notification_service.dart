import 'managecare_api_client.dart';

/// Sends push notifications through the ManageCare API. The server saves each
/// one in the recipient's notification feed and delivers it with Firebase
/// Cloud Messaging.
class PushNotificationService {
  /// Notify the owner of a business.
  Future<void> sendNotificationToBusinessOwners({
    required String businessId,
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    try {
      final response =
          await ManagecareApiClient.instance.get('/api/businesses/$businessId');
      final row = response is Map && response['data'] is Map
          ? response['data'] as Map
          : (response is Map ? response : null);
      final ownerId = (row?['owner_id'] ?? row?['ownerId'])?.toString();

      if (ownerId == null || ownerId.isEmpty) {
        print('[PushNotificationService] No owner found for business: $businessId');
        return;
      }

      await sendNotificationToUser(
        userId: ownerId,
        businessId: businessId,
        title: title,
        body: body,
        data: data,
      );
    } catch (e) {
      print('[PushNotificationService] Error sending notification to business owners: $e');
    }
  }

  /// Notify one member of a business.
  Future<void> sendNotificationToUser({
    required String userId,
    required String businessId,
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    try {
      await ManagecareApiClient.instance.post('/api/push/send', body: {
        'title': title,
        'body': body,
        'business_id': businessId,
        'user_id': userId,
        if (data != null) 'data': data,
      });
    } catch (e) {
      print('[PushNotificationService] Error sending notification to user: $e');
    }
  }
}

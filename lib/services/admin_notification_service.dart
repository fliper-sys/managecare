import 'dart:async';

import '../models/admin_notification_model.dart';
import 'managecare_api_client.dart';

/// Reads and manages the platform admin notification feed through the
/// ManageCare API. Notifications are created by the server itself.
class AdminNotificationService {
  final ManagecareApiClient _api = ManagecareApiClient.instance;

  Future<List<AdminNotification>> _fetch({required bool unreadOnly}) async {
    final response = await _api.get(
      '/api/admin/notifications',
      query: unreadOnly ? {'unread': 'true'} : null,
    );
    final rows = response is List
        ? response
        : (response is Map && response['data'] is List
            ? response['data'] as List
            : const []);
    return rows
        .whereType<Map>()
        .map((r) => AdminNotification.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  /// Polls the feed every 20 seconds, starting immediately.
  Stream<List<AdminNotification>> _poll({required bool unreadOnly}) async* {
    while (true) {
      try {
        yield await _fetch(unreadOnly: unreadOnly);
      } catch (e) {
        print('Error loading admin notifications: $e');
        yield const <AdminNotification>[];
      }
      await Future<void>.delayed(const Duration(seconds: 20));
    }
  }

  Stream<List<AdminNotification>> getNotificationsStream() =>
      _poll(unreadOnly: false);

  Stream<List<AdminNotification>> getUnreadNotificationsStream() =>
      _poll(unreadOnly: true);

  Future<void> markAsRead(String notificationId) async {
    try {
      await _api.patch('/api/admin/notifications/$notificationId/read');
    } catch (e) {
      print('Error marking notification as read: $e');
    }
  }

  Future<void> markAllAsRead() async {
    try {
      await _api.post('/api/admin/notifications/read-all');
    } catch (e) {
      print('Error marking all notifications as read: $e');
    }
  }

  Future<void> deleteNotification(String notificationId) async {
    try {
      await _api.delete('/api/admin/notifications/$notificationId');
    } catch (e) {
      print('Error deleting notification: $e');
    }
  }

  Future<void> deleteReadNotifications() async {
    try {
      await _api.delete('/api/admin/notifications/read');
    } catch (e) {
      print('Error deleting read notifications: $e');
    }
  }
}

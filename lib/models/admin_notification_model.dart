import '../core/utils/datetime_utils.dart';

class AdminNotification {
  final String id;
  final String type; // 'payment', 'business', 'user', 'subscription'
  final String title;
  final String message;
  final Map<String, dynamic> data;
  final bool isRead;
  final DateTime createdAt;

  AdminNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.data,
    this.isRead = false,
    required this.createdAt,
  });

  factory AdminNotification.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    return AdminNotification(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'general').toString(),
      title: (json['title'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      data: rawData is Map ? Map<String, dynamic>.from(rawData) : {},
      isRead: (json['is_read'] ?? json['isRead']) == true,
      createdAt: parseTimestamp(json['created_at'] ?? json['createdAt']),
    );
  }
}
